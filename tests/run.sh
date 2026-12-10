#!/usr/bin/env bash
# iter-sbx test suite. Runs without Lima: limactl is replaced by a stub that records its calls.
# Usage: tests/run.sh
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
CLI="$ROOT/bin/iter-sbx"
PASS=0; FAIL=0

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

export HOME="$WORK/home"
export ITER_SBX_CONFIG_DIR="$WORK/config"
export ITER_SBX_LIMACTL="$WORK/limactl"
export STUB_LOG="$WORK/limactl.log"
export STUB_STATE="$WORK/state"
mkdir -p "$HOME/projects/app/src" "$HOME/projects/other" "$STUB_STATE"

cat > "$ITER_SBX_LIMACTL" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$STUB_LOG"
case "$1" in
  list)   name="${*: -1}"; [ -f "$STUB_STATE/$name" ] && cat "$STUB_STATE/$name"; exit 0 ;;
  create) for a in "$@"; do case "$a" in --name=*) echo Stopped > "$STUB_STATE/${a#--name=}";; esac; done ;;
  start)  echo Running > "$STUB_STATE/$2" ;;
  stop)   echo Stopped > "$STUB_STATE/$2" ;;
  delete) rm -f "$STUB_STATE/${*: -1}" ;;
  shell)  [ -n "${STUB_SHELL_SLEEP:-}" ] && sleep "$STUB_SHELL_SLEEP" ;;
esac
exit 0
EOF
chmod +x "$ITER_SBX_LIMACTL"

ok()   { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
fail() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; [ -n "${2:-}" ] && printf '       %s\n' "$2"; }
expect_ok()   { local d="$1"; shift; if out="$("$@" </dev/null 2>&1)"; then ok "$d"; else fail "$d" "$out"; fi; }
expect_fail() { local d="$1" pat="$2"; shift 2
  if out="$("$@" </dev/null 2>&1)"; then fail "$d" "expected failure, got: $out"
  elif printf '%s' "$out" | grep -qF -- "$pat"; then ok "$d"; else fail "$d" "wrong message: $out"; fi; }
contains() { if printf '%s' "$2" | grep -qF -- "$3"; then ok "$1"; else fail "$1" "missing '$3' in: $2"; fi; }
lacks()    { if printf '%s' "$2" | grep -qF -- "$3"; then fail "$1" "unexpected '$3' in: $2"; else ok "$1"; fi; }

echo "CLI: validation"
expect_fail "create requires --name"        "--name is required"   "$CLI" create --mount "$HOME/projects/app"
expect_fail "create requires --mount"       "--mount is required"  "$CLI" create --name app
expect_fail "rejects invalid name"          "invalid name"         "$CLI" create --name "App_1" --mount "$HOME/projects/app"
expect_fail "rejects missing folder"        "folder not found"     "$CLI" create --name app --mount "$HOME/nope"
expect_fail "refuses to mount home"         "whole home"           "$CLI" create --name app --mount "$HOME"
expect_fail "refuses parent of home"        "contains your home"   "$CLI" create --name app --mount "$WORK"
mkdir -p "$HOME/.ssh/keys"
expect_fail "refuses ~/.ssh"                "credentials"          "$CLI" create --name app --mount "$HOME/.ssh/keys"
expect_fail "rejects unknown agent"         "unknown agent"        "$CLI" create --name app --mount "$HOME/projects/app" --agent cursor
expect_fail "rejects bad domain"            "invalid domain"       "$CLI" create --name app --mount "$HOME/projects/app" --allow-domain 'evil.com/x'
expect_fail "rejects bad port"              "invalid port"         "$CLI" create --name app --mount "$HOME/projects/app" --allow-port 70000
expect_fail "rejects bad cpus"              "positive whole"       "$CLI" create --name app --mount "$HOME/projects/app" --cpus 0
bad_dir="$HOME/projects/bad
DNS=allow"
mkdir -p "$bad_dir"
expect_fail "refuses a path with a line break" "line break"     "$CLI" create --name bad --mount "$bad_dir"
expect_fail "start outside any sandbox"     "no sandbox mounts"    bash -c "cd '$HOME/projects/other' && '$CLI' start claude"

echo "CLI: create"
: > "$STUB_LOG"
expect_ok "create with defaults" "$CLI" create --name app --mount "$HOME/projects/app"
conf="$(cat "$ITER_SBX_CONFIG_DIR/app.conf")"
contains "conf: all agents by default" "$conf" "AGENTS=claude,codex,gemini,copilot"
contains "conf: default cpus"           "$conf" "CPUS=4"
contains "conf: default memory"         "$conf" "MEMORY=8"
contains "conf: default disk"           "$conf" "DISK=50"
contains "conf: dns blocked"            "$conf" "DNS=block"
contains "conf: auto-stop on"           "$conf" "AUTO_STOP=on"
contains "conf: absolute mount"         "$conf" "MOUNT=$HOME/projects/app"
log="$(cat "$STUB_LOG")"
contains "limactl create flags"   "$log" "create --name=app --mount-only $HOME/projects/app:w --cpus=4 --memory=8 --disk=50"
contains "docker template"        "$log" "template:docker"
contains "runs provision as root" "$log" "sudo env ITER_SBX_UPGRADE=0 bash /tmp/iter-sbx/provision.sh"
contains "copies pinned versions"  "$log" "versions.sh app:/tmp/iter-sbx/versions.sh"
contains "copies the self-test"     "$log" "selftest.sh app:/tmp/iter-sbx/selftest.sh"
expect_fail "duplicate name"   "already exists"   "$CLI" create --name app --mount "$HOME/projects/other"
expect_fail "duplicate folder" "already used"     "$CLI" create --name app2 --mount "$HOME/projects/app"

: > "$STUB_LOG"
expect_ok "create with options" "$CLI" create -n other -m "$HOME/projects/other" --cpus 2 --memory 4 --disk 20 \
  --agent claude --allow-domain api.nuget.org --allow-port 1433 --allow-port 5672,10000-10002 --read-only --no-rosetta
conf="$(cat "$ITER_SBX_CONFIG_DIR/other.conf")"
contains "conf: one agent"     "$conf" "AGENTS=claude"
contains "conf: domains"       "$conf" "DOMAINS=api.nuget.org"
contains "conf: ports merged"  "$conf" "PORTS=1433,5672,10000-10002"
contains "conf: read-only"     "$conf" "MOUNT_MODE=ro"
log="$(cat "$STUB_LOG")"
contains "read-only mount has no :w" "$log" "--mount-only $HOME/projects/other --cpus=2"
lacks    "no rosetta flag"           "$log" "--rosetta"

echo "CLI: start / update / list / delete"
: > "$STUB_LOG"
expect_ok "start from a subfolder" bash -c "cd '$HOME/projects/app/src' && '$CLI' start claude"
contains "start resolves VM and workdir" "$(cat "$STUB_LOG")" "shell --workdir $HOME/projects/app/src app iter-sbx-run claude"
expect_fail "start rejects unknown agent" "unknown agent" bash -c "cd '$HOME/projects/app' && '$CLI' start cursor"
: > "$STUB_LOG"
expect_ok "start with --name from anywhere" bash -c "cd / && '$CLI' start --name other"
contains "start --name uses mount as workdir" "$(cat "$STUB_LOG")" "shell --workdir $HOME/projects/other other iter-sbx-run"
: > "$STUB_LOG"
expect_ok "start NAME -a AGENT from anywhere" bash -c "cd / && '$CLI' start other -a claude"
contains "start NAME -a AGENT" "$(cat "$STUB_LOG")" "shell --workdir $HOME/projects/other other iter-sbx-run claude"
: > "$STUB_LOG"
expect_ok "start AGENT NAME (positional name)" bash -c "cd / && '$CLI' start claude --name other"
contains "start AGENT --name NAME" "$(cat "$STUB_LOG")" "other iter-sbx-run claude"
: > "$STUB_LOG"
expect_ok "start bash opens a sandboxed shell" bash -c "cd '$HOME/projects/app' && '$CLI' start bash"
contains "start bash" "$(cat "$STUB_LOG")" "app iter-sbx-run bash"
expect_fail "start NAME rejects unknown sandbox" "not found"     bash -c "cd / && '$CLI' start nope -a claude"
expect_fail "start NAME rejects unknown agent"   "unknown agent" bash -c "cd / && '$CLI' start other -a cursor"
expect_fail "start rejects bad name"             "invalid name"  bash -c "cd / && '$CLI' start ../x -a claude"

expect_ok "update adds ports/domains" bash -c "cd '$HOME/projects/app' && '$CLI' update --allow-port 1433 --allow-domain api.nuget.org --allow-dns"
conf="$(cat "$ITER_SBX_CONFIG_DIR/app.conf")"
contains "update: port"   "$conf" "PORTS=1433"
contains "update: domain" "$conf" "DOMAINS=api.nuget.org"
contains "update: dns"    "$conf" "DNS=allow"
expect_ok "update resets ports" "$CLI" update --name app --reset-ports --allow-port 5055
contains "update: reset ports" "$(cat "$ITER_SBX_CONFIG_DIR/app.conf")" "PORTS=5055"

echo "CLI: auto-stop"
wait_for_log() { local _; for _ in 1 2 3 4 5 6 7 8 9 10; do grep -qF -- "$1" "$STUB_LOG" && return 0; sleep 0.2; done; return 1; }
: > "$STUB_LOG"
expect_ok "start (last session)" bash -c "cd '$HOME/projects/app' && '$CLI' start claude"
if wait_for_log "stop app"; then ok "last session closed stops the VM"; else fail "last session closed stops the VM" "$(cat "$STUB_LOG")"; fi
sleep 30 & other_pid=$!
mkdir -p "$ITER_SBX_CONFIG_DIR/sessions/app" && : > "$ITER_SBX_CONFIG_DIR/sessions/app/$other_pid"
: > "$STUB_LOG"
expect_ok "start while another session is open" bash -c "cd '$HOME/projects/app' && '$CLI' shell"
sleep 1
lacks "VM keeps running while another session is open" "$(cat "$STUB_LOG")" "stop app"
kill "$other_pid" 2>/dev/null; wait "$other_pid" 2>/dev/null
: > "$STUB_LOG"
expect_ok "start after the other session died" bash -c "cd '$HOME/projects/app' && '$CLI' start claude"
if wait_for_log "stop app"; then ok "stale session is ignored"; else fail "stale session is ignored" "$(cat "$STUB_LOG")"; fi
if [ -z "$(ls "$ITER_SBX_CONFIG_DIR/sessions/app")" ]; then ok "session files cleaned up"; else fail "session files cleaned up" "$(ls "$ITER_SBX_CONFIG_DIR/sessions/app")"; fi
: > "$STUB_LOG"
(cd "$HOME/projects/app" && STUB_SHELL_SLEEP=30 "$CLI" start claude >/dev/null 2>&1) &
sess_pid=$!
sleep 1
pkill -HUP -f "iter-sbx start claude" 2>/dev/null
wait "$sess_pid" 2>/dev/null
pkill -f "sleep 30" 2>/dev/null
if wait_for_log "stop app"; then ok "closing the terminal (SIGHUP) stops the VM"; else fail "closing the terminal (SIGHUP) stops the VM" "$(cat "$STUB_LOG")"; fi
expect_ok "update --no-auto-stop" "$CLI" update --name app --no-auto-stop
contains "conf: auto-stop off" "$(cat "$ITER_SBX_CONFIG_DIR/app.conf")" "AUTO_STOP=off"
: > "$STUB_LOG"
expect_ok "start with auto-stop off" bash -c "cd '$HOME/projects/app' && '$CLI' start claude"
sleep 1
lacks "auto-stop off keeps the VM running" "$(cat "$STUB_LOG")" "stop app"
lacks "auto-stop toggle does not re-provision" "$(cat "$STUB_LOG")" "provision.sh"

echo "CLI: check"
echo Running > "$STUB_STATE/app"; : > "$STUB_LOG"
expect_ok "check by name" bash -c "cd / && '$CLI' check app"
contains "check runs the self-test as root" "$(cat "$STUB_LOG")" "shell --workdir / app sudo bash /usr/local/lib/iter-sbx/selftest.sh"
lacks    "check leaves a running VM running" "$(cat "$STUB_LOG")" "stop app"
echo Stopped > "$STUB_STATE/app"; : > "$STUB_LOG"
expect_ok "check a stopped VM" "$CLI" check --name app
contains "check stops a VM it started" "$(cat "$STUB_LOG")" "stop app"
expect_fail "check unknown sandbox" "not found" bash -c "cd / && '$CLI' check nope"

list="$("$CLI" list)"
contains "list shows sandbox" "$list" "app"
expect_fail "delete needs --yes without tty" "--yes" "$CLI" delete --name other
expect_ok "delete" "$CLI" delete --name other --yes
if [ ! -f "$ITER_SBX_CONFIG_DIR/other.conf" ]; then ok "delete removes config"; else fail "delete removes config"; fi

echo "Guest: rendered files"
cat > "$WORK/sbx.conf" <<EOF
NAME=app
MOUNT=/Users/me/projects/app
AGENTS=claude,copilot
DOMAINS=api.nuget.org
PORTS=1433,5672,10000-10002
DNS=block
EOF
bash "$ROOT/libexec/iter-sbx/guest/provision.sh" --render "$WORK/sbx.conf" "$WORK/render"
filter="$(cat "$WORK/render/filter")"
contains "filter: claude domain"  "$filter" '(^|\.)anthropic\.com$'
contains "filter: copilot domain" "$filter" '(^|\.)github\.com$'
contains "filter: extra domain"   "$filter" '(^|\.)api\.nuget\.org$'
lacks    "filter: no openai"      "$filter" 'openai'
nft="$(cat "$WORK/render/iter-sbx-agent.nft")"
contains "nft: ports"       "$nft" 'tcp dport { 8888, 1433, 5672, 10000-10002 } accept'
contains "nft: dns blocked" "$nft" 'udp dport 53 reject'
contains "nft: established" "$nft" 'ct state established,related accept'
sed 's/^DNS=block/DNS=allow/' "$WORK/sbx.conf" > "$WORK/sbx2.conf" && mv "$WORK/sbx2.conf" "$WORK/sbx.conf"
bash "$ROOT/libexec/iter-sbx/guest/provision.sh" --render "$WORK/sbx.conf" "$WORK/render2"
lacks "nft: dns allowed" "$(cat "$WORK/render2/iter-sbx-agent.nft")" 'dport 53'
if command -v nft >/dev/null 2>&1; then
  # the test machine has no 'agent' user: check the syntax with root instead
  sed 's/skuid "agent"/skuid "root"/' "$WORK/render/iter-sbx-agent.nft" > "$WORK/check.nft"
  if out="$(nft -c -f "$WORK/check.nft" 2>&1)"; then ok "nft: syntax check"; else fail "nft: syntax check" "$out"; fi
fi

echo "Guest: pinned versions"
# shellcheck source=libexec/iter-sbx/guest/versions.sh
. "$ROOT/libexec/iter-sbx/guest/versions.sh"
for v in SBX_NODE_VERSION SBX_CLAUDE_VERSION SBX_CODEX_VERSION SBX_GEMINI_VERSION SBX_COPILOT_VERSION; do
  if printf '%s' "${!v}" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'; then ok "$v is an exact version"; else fail "$v is an exact version" "${!v}"; fi
done
for v in SBX_NODE_SHA256_ARM64 SBX_NODE_SHA256_X64 SBX_CLAUDE_SHA256_ARM64 SBX_CLAUDE_SHA256_X64; do
  if printf '%s' "${!v}" | grep -Eq '^[0-9a-f]{64}$'; then ok "$v is a sha256"; else fail "$v is a sha256" "${!v}"; fi
done

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
