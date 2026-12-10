#!/bin/bash
# iter-sbx guest provisioning. Runs as root inside the Lima VM.
#   sudo bash provision.sh <sbx.conf>            apply the configuration (idempotent)
#   bash provision.sh --render <sbx.conf> <dir>  only write the generated files to <dir> (used by tests)
#
# Order matters: the isolation (agent user, proxy, firewall, bubblewrap) is set up BEFORE
# anything is downloaded for the agents, and the launcher (iter-sbx-run) is installed LAST,
# only after the self-test passes. If any step fails, the sandbox cannot be started.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=libexec/iter-sbx/guest/lib.sh
. "$HERE/lib.sh"
# shellcheck source=libexec/iter-sbx/guest/agents.sh
. "$HERE/agents.sh"

LOG=/var/log/iter-sbx/provision.log

step() { printf '\n==> %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
fail() { printf 'iter-sbx: %s\n' "$*" >&2; exit 1; }

render_all() {
  local out="$1"
  mkdir -p "$out"
  sbx_render_filter "$ITER_SBX_AGENTS" "${ITER_SBX_DOMAINS:-}" > "$out/filter"
  sbx_render_tinyproxy_block > "$out/tinyproxy.block"
  sbx_render_nft "${ITER_SBX_PORTS:-}" "${ITER_SBX_DNS:-block}" > "$out/iter-sbx-agent.nft"
}

if [ "${1:-}" = "--render" ]; then
  sbx_load_conf "$2"
  render_all "$3"
  exit 0
fi

CONF="${1:?usage: provision.sh <sbx.conf>}"
[ "$(id -u)" -eq 0 ] || { echo "provision.sh must run as root" >&2; exit 1; }

# ---------------------------------------------------------------- log
# Everything below is shown on the terminal and saved to $LOG (previous run kept as .1).
install -d -m 700 "$(dirname "$LOG")"
[ ! -f "$LOG" ] || mv -f "$LOG" "$LOG.1"
exec > >(tee "$LOG") 2>&1
echo "iter-sbx provisioning started $(date -u '+%Y-%m-%d %H:%M:%S UTC')"

RENDER="$(mktemp -d)"
on_exit() {
  local status=$?
  rm -rf "$RENDER"
  if [ "$status" -ne 0 ]; then
    printf '\niter-sbx: provisioning FAILED (exit code %s). The sandbox cannot be started until it succeeds.\n' "$status"
    printf 'iter-sbx: full log inside the VM: %s\n' "$LOG"
  fi
}
trap on_exit EXIT

sbx_load_conf "$CONF"
ADMIN_USER="${SUDO_USER:-}"
export DEBIAN_FRONTEND=noninteractive
render_all "$RENDER"

# Fail closed: without the launcher, 'iter-sbx start' cannot open the agent. It is put back
# at the very end, only if every step and the self-test succeed.
rm -f /usr/local/bin/iter-sbx-run

# ---------------------------------------------------------------- 1. isolation
step "System packages"
apt-get update -qq
apt-get install -y -qq tinyproxy nftables bubblewrap curl ca-certificates xz-utils >/dev/null

step "Agent user (no sudo)"
if ! id agent >/dev/null 2>&1; then
  useradd -m -s /bin/bash agent
fi
chmod 700 /home/agent
if id -nG agent | tr ' ' '\n' | grep -qx sudo; then
  gpasswd -d agent sudo >/dev/null
fi

step "Proxy with domain allowlist (tinyproxy)"
install -m 644 "$RENDER/filter" /etc/tinyproxy/filter
sed -i '/^# iter-sbx begin$/,/^# iter-sbx end$/d' /etc/tinyproxy/tinyproxy.conf
cat "$RENDER/tinyproxy.block" >> /etc/tinyproxy/tinyproxy.conf
if [ -f /etc/apparmor.d/tinyproxy ]; then
  # Ubuntu's AppArmor profile does not let tinyproxy read a filter file.
  echo '/etc/tinyproxy/filter r,' > /etc/apparmor.d/local/tinyproxy
  apparmor_parser -r /etc/apparmor.d/tinyproxy
fi
systemctl enable tinyproxy >/dev/null 2>&1
systemctl restart tinyproxy
sed 's/^/  allow: /' /etc/tinyproxy/filter

step "Firewall for the agent user (nftables)"
install -m 644 "$RENDER/iter-sbx-agent.nft" /etc/iter-sbx-agent.nft
grep -qxF 'include "/etc/iter-sbx-agent.nft"' /etc/nftables.conf \
  || echo 'include "/etc/iter-sbx-agent.nft"' >> /etc/nftables.conf
nft -f /etc/iter-sbx-agent.nft
systemctl enable nftables >/dev/null 2>&1
echo "  local ports: $ITER_SBX_PROXY_PORT (proxy)${ITER_SBX_PORTS:+, $ITER_SBX_PORTS}; DNS: ${ITER_SBX_DNS:-block}"

if [ "${ITER_SBX_BWRAP:-on}" != "off" ]; then
  step "bubblewrap"
  bwrap_test() { sudo -u agent bwrap --ro-bind / / --dev /dev --proc /proc --unshare-all true 2>/dev/null; }
  if ! bwrap_test; then
    # Ubuntu restricts unprivileged user namespaces through AppArmor.
    if ! grep -lqs '/usr/bin/bwrap' /etc/apparmor.d/* 2>/dev/null; then
      cat > /etc/apparmor.d/iter-sbx-bwrap <<'EOF'
abi <abi/4.0>,
include <tunables/global>

profile iter-sbx-bwrap /usr/bin/bwrap flags=(unconfined) {
  userns,
  include if exists <local/iter-sbx-bwrap>
}
EOF
      apparmor_parser -r /etc/apparmor.d/iter-sbx-bwrap
    fi
  fi
  bwrap_test || fail "bubblewrap cannot create a sandbox in this VM. See docs/troubleshooting.md, or run 'iter-sbx update --no-bwrap' (less isolation)."
  echo "  bwrap OK"
fi

step "Sandbox config"
install -d -m 755 /etc/iter-sbx
install -m 644 "$CONF" /etc/iter-sbx/sbx.conf
[ -f /etc/iter-sbx/agent.env ] || install -m 600 /dev/null /etc/iter-sbx/agent.env
install -m 644 "$HERE/lib.sh" /usr/local/lib/iter-sbx-lib.sh
install -d -m 755 /usr/local/lib/iter-sbx
install -m 644 "$HERE/selftest.sh" /usr/local/lib/iter-sbx/selftest.sh   # for 'iter-sbx check'

# ---------------------------------------------------------------- 2. agents
step "Agents: $ITER_SBX_AGENTS"
for agent in $(sbx_list "$ITER_SBX_AGENTS"); do
  # called without '||' on purpose: that would turn off 'set -e' inside the installers
  sbx_install_agent "$agent"
done

if [ -n "$ADMIN_USER" ]; then
  step "Docker for $ADMIN_USER (starts at boot, empty)"
  loginctl enable-linger "$ADMIN_USER"
  echo "  docker is only reachable by $ADMIN_USER; the agent only reaches the allowed ports"
fi

# ---------------------------------------------------------------- 3. self-test
# Checks every promise of the sandbox through the real launcher. Any failed check stops
# here, so the launcher is not installed and the agent cannot be started.
step "Self-test"
bash "$HERE/selftest.sh" "$HERE/iter-sbx-run" \
  || fail "the self-test failed (see above). The sandbox stays locked until 'iter-sbx update' passes."

# ---------------------------------------------------------------- 4. launcher
step "Launcher"
install -m 755 "$HERE/iter-sbx-run" /usr/local/bin/iter-sbx-run
echo "  /usr/local/bin/iter-sbx-run"

echo
echo "iter-sbx: sandbox '$ITER_SBX_NAME' is ready."
