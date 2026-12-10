#!/bin/bash
# iter-sbx self-test: checks, inside the VM, everything the sandbox promises (README).
# Runs as root (via sudo). Run by provision.sh at the end of every create/update, and by
# 'iter-sbx check' on the Mac at any time.
#   selftest.sh [launcher]    default launcher: /usr/local/bin/iter-sbx-run
#
# Every check that involves the agent runs through the real launcher, as the 'agent' user,
# inside bubblewrap, in the project folder: exactly what 'iter-sbx start' does.
# Exit code: 0 when every check passed (warnings allowed), 1 otherwise.
set -uo pipefail   # no -e: many checks are expected to fail

LAUNCHER="${1:-/usr/local/bin/iter-sbx-run}"
[ "$(id -u)" -eq 0 ] || { echo "selftest.sh must run as root" >&2; exit 1; }
[ -f "$LAUNCHER" ] || { echo "iter-sbx: launcher not found ($LAUNCHER): run 'iter-sbx update'" >&2; exit 1; }
# shellcheck source=libexec/iter-sbx/guest/lib.sh
. /usr/local/lib/iter-sbx-lib.sh
sbx_load_conf /etc/iter-sbx/sbx.conf || exit 1

MOUNT="${ITER_SBX_MOUNT:?}"
BWRAP="${ITER_SBX_BWRAP:-on}"
DNS="${ITER_SBX_DNS:-block}"
ADMIN="${SUDO_USER:-}"
FAILED=0
WARNED=0

pass() { printf '  ok    %s\n' "$1"; }
bad()  { printf '  FAIL  %s\n' "$1"; [ -z "${2:-}" ] || printf '        %s\n' "$2"; FAILED=$((FAILED+1)); }
soft() { printf '  WARN  %s\n' "$1"; [ -z "${2:-}" ] || printf '        %s\n' "$2"; WARNED=$((WARNED+1)); }
section() { printf '\n  %s\n' "$1"; }

# in_sandbox <script>: run a bash script as the agent, inside the sandbox
in_sandbox() { (cd "$MOUNT" && bash "$LAUNCHER" bash -c "$1") </dev/null >/dev/null 2>&1; }
# expect_yes|expect_no <description> <script> [hint if it goes wrong]
expect_yes() { if in_sandbox "$2"; then pass "$1"; else bad "$1" "${3:-}"; fi; }
expect_no()  { if in_sandbox "$2"; then bad "$1" "${3:-}"; else pass "$1"; fi; }

echo "iter-sbx self-test for sandbox '$ITER_SBX_NAME' ($MOUNT)"

# ---------------------------------------------------------------- project folder
section "Project folder"
if [ "${ITER_SBX_MOUNT_MODE:-rw}" = "ro" ]; then
  expect_no "agent cannot write to the read-only project" \
    'f=".iter-sbx-selftest-$$"; touch "$f" && rm -f "$f"' \
    "the project was mounted with --read-only but the agent could write to it"
else
  expect_yes "agent can create, edit and delete files in the project" \
    'f=".iter-sbx-selftest-$$"; echo a > "$f" && echo b >> "$f" && [ "$(wc -l < "$f")" -eq 2 ] && rm "$f"' \
    "the agent user cannot write to $MOUNT: check the folder permissions on the Mac"
fi

# ---------------------------------------------------------------- agents
section "Agents"
for agent in $(sbx_list "$ITER_SBX_AGENTS"); do
  cmd="$(sbx_agent_command "$agent")"
  expect_yes "$agent is installed and starts" "timeout 60 $cmd --version" \
    "run 'iter-sbx update --upgrade-agents'"
done

# ---------------------------------------------------------------- privileges
section "Privileges"
expect_no "agent cannot use sudo"                   'sudo -n true'
expect_no "agent cannot write to /usr/local/bin"    'touch /usr/local/bin/.iter-sbx-selftest'
expect_no "agent cannot write to /etc"              'touch /etc/.iter-sbx-selftest'
expect_no "agent cannot read or change the firewall" '/usr/sbin/nft list ruleset'

# ---------------------------------------------------------------- isolation
section "Isolation (bubblewrap)"
if [ "$BWRAP" = "off" ]; then
  soft "bubblewrap is off (--no-bwrap): the agent can see the rest of the VM" \
    "turn it back on with 'iter-sbx update --bwrap'"
else
  admin_home="$( [ -z "$ADMIN" ] || getent passwd "$ADMIN" | cut -d: -f6)"   # Lima uses /home/USER.linux
  if [ -n "$admin_home" ]; then
    expect_no "agent cannot see the VM admin's home ($admin_home)" "ls '$admin_home'"
  fi
  expect_no "agent cannot see other processes"         'grep -qs tinyproxy /proc/[0-9]*/comm'
  expect_no "agent cannot see system sockets in /run"  'ls /run/systemd'
fi

# ---------------------------------------------------------------- docker
section "Docker"
socks="/var/run/docker.sock"
if [ -n "$ADMIN" ] && id "$ADMIN" >/dev/null 2>&1; then socks="$socks /run/user/$(id -u "$ADMIN")/docker.sock"; fi
docker_probe=""
for s in $socks; do
  docker_probe="$docker_probe curl -sf --max-time 3 --unix-socket $s http://docker/_ping ||"
done
expect_no "agent cannot reach Docker" "$docker_probe false"

# ---------------------------------------------------------------- network
section "Network"
first_agent="$(sbx_list "$ITER_SBX_AGENTS" | head -1)"
domain="$(sbx_agent_domains "$first_agent" | awk '{print $1}')"

# the agent's own environment already points HTTP(S)_PROXY at tinyproxy
if in_sandbox "curl -s -o /dev/null --max-time 15 https://$domain"; then
  pass "agent reaches $domain through the proxy"
else
  soft "agent could not reach $domain through the proxy" \
    "network problem or missing domain: see docs/troubleshooting.md"
fi

expect_no "proxy blocks domains outside the allowlist (example.com)" \
  'curl -s -o /dev/null --max-time 10 https://example.com' \
  "the domain allowlist is not working: check /etc/tinyproxy/filter"

# Direct access is tested by IP (resolved here, as root), so blocked DNS alone
# cannot make this check pass: only the firewall can.
ip="$(getent ahostsv4 "$domain" | awk 'NR==1 {print $1}')"
if [ -n "$ip" ]; then
  expect_no "agent cannot reach the internet without the proxy ($domain = $ip)" \
    "curl -s -o /dev/null --max-time 5 --noproxy '*' --resolve $domain:443:$ip https://$domain" \
    "the firewall is not working: check 'nft list table inet iter_sbx_agent'"
else
  bad "agent cannot reach the internet without the proxy" "could not resolve $domain to run the check"
fi

if [ "$DNS" = "allow" ]; then
  soft "DNS is allowed for the agent (--allow-dns)" "block it again with 'iter-sbx update --block-dns'"
elif [ "$BWRAP" = "off" ]; then
  # Without bubblewrap the agent can reach systemd-resolved through its socket in /run,
  # which the firewall cannot see. Known limit of --no-bwrap (docs/threat-model.md).
  if in_sandbox 'getent hosts example.com'; then
    soft "agent can resolve DNS names through systemd-resolved (because of --no-bwrap)"
  else
    pass "agent cannot resolve DNS names"
  fi
else
  expect_no "agent cannot resolve DNS names" 'getent hosts example.com' \
    "DNS should be blocked: check the firewall and that /run is not visible in the sandbox"
fi

# ---------------------------------------------------------------- summary
echo
if [ "$FAILED" -gt 0 ]; then
  echo "iter-sbx: self-test FAILED: $FAILED check(s) failed, $WARNED warning(s)."
  exit 1
fi
echo "iter-sbx: self-test passed ($WARNED warning(s))."
