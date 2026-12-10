# AGENTS.md

Guidance for AI coding agents working on this repository.

## What this project is

`iter-sbx` is a Bash CLI for macOS that creates one Lima VM per project and runs an AI coding agent (Claude Code, Codex, Gemini, Copilot) inside it, isolated by: an `agent` user without sudo, a tinyproxy domain allowlist, a per-user nftables firewall (DNS blocked), and bubblewrap. **It is a security tool**: every change must be judged by whether it widens what the agent inside the sandbox can reach.

## Layout

| Path | Runs on | Role |
| --- | --- | --- |
| `bin/iter-sbx` | Mac (host) | The CLI: `create`, `start`, `shell`, `update`, `stop`, `delete`, `list` |
| `libexec/iter-sbx/guest/lib.sh` | Mac **and** VM | Shared helpers: config parsing, agent domains, tinyproxy filter and nftables rendering, validation |
| `libexec/iter-sbx/guest/provision.sh` | VM, as root | Isolation first (user, proxy, firewall, bwrap), then agents, then a fatal self-test, then the launcher. Logs to `/var/log/iter-sbx/provision.log` |
| `libexec/iter-sbx/guest/agents.sh` | VM, as root | Installs Node.js and the agents into `/usr/local`, verifying checksums |
| `libexec/iter-sbx/guest/versions.sh` | VM | Pinned versions and SHA-256 checksums of everything installed in the VM |
| `tools/check-versions.sh` | Mac | Prints the newest versions/checksums in `versions.sh` format |
| `libexec/iter-sbx/guest/iter-sbx-run` | VM | Launches the agent as `agent` inside bubblewrap with a clean environment |
| `libexec/iter-sbx/guest/selftest.sh` | VM, as root | Checks every README promise through the real launcher; run by `provision.sh` and `iter-sbx check` |
| `tests/run.sh` | Mac or Linux | Test suite; `limactl` is replaced by a stub that logs its calls |
| `Formula/iter-sbx.rb` | — | Homebrew formula template |
| `docs/` | — | Threat model, troubleshooting, VS Code, release process |

Flow: `create` validates input → writes `~/.config/iter-sbx/NAME.conf` → `limactl create` + `start` → `provision()` copies the guest scripts and the conf into `/tmp/iter-sbx` and runs `provision.sh` as root. `start` → `run_session` → `limactl shell ... iter-sbx-run AGENT`.

## Commands

```bash
make lint    # shellcheck -x on all shell files
make test    # bash tests/run.sh (no Lima needed)
make check   # both
sudo make test   # on Linux: also syntax-checks the generated nftables rules
```

Run `make check` before finishing any change. CI runs it on Ubuntu and runs the tests on macOS with `/bin/bash` (3.2).

## Hard rules

1. **Bash 3.2 compatibility** for `bin/iter-sbx` and `lib.sh` (macOS ships Bash 3.2). No associative arrays, `mapfile`/`readarray`, `${var,,}`/`${var^^}`, `declare -n`, `&>>`, negative array indices, or `|&`. Guest-only scripts (`provision.sh`, `agents.sh`, `iter-sbx-run`) run on Ubuntu's Bash and may use newer features.
2. **Guest scripts must be idempotent.** `iter-sbx update` re-runs `provision.sh` on an existing VM. Use markers (`# iter-sbx begin` / `# iter-sbx end`), `grep -q ... ||` guards and `install` instead of blind appends.
3. **Never source a config file.** Configs are parsed line by line (`conf_get`, `sbx_load_conf`) and only whitelisted keys are accepted.
4. **Security defaults stay closed.** Anything that lets the agent reach more (domains, ports, DNS, disabling bwrap, new mounts, sudo, Docker socket) must be opt-in via a flag and documented in `docs/threat-model.md`.
5. **The agent must never get:** root or sudo, write access to `/usr`, `/etc` or `/usr/local`, the Docker socket, files from the Mac outside the mounted project, or the ability to edit its own sandbox config (which lives on the Mac, outside the project).
6. **Validate all user input** with the existing helpers (`validate_name`, `validate_mount`, `sbx_valid_domain`, `sbx_valid_port`, `validate_number`) before it reaches `limactl`, tinyproxy or nftables.
7. Keep `set -euo pipefail` at the top of executable scripts, and quote every variable expansion.
8. **Provisioning is fail-closed.** Keep the order in `provision.sh`: isolation before any agent download, `iter-sbx-run` removed at the start and installed only after the self-test. Security self-test checks must `fail`, never just `warn`. **Every new promise in the README needs a check in `selftest.sh`.**
9. **Never call installer functions with `||` or inside `if`**: that disables `set -e` inside them, so a failed download or checksum would be ignored.
10. **Pin everything installed in the VM** in `versions.sh` (exact versions; SHA-256 for binaries/tarballs). No `curl | bash`, no `latest`.

## Common changes

- **New config key**: update all three places: `write_conf` and `load_conf_globals` in `bin/iter-sbx`, and the key whitelist in `sbx_load_conf` (`lib.sh`). Then add tests and document the option in `README.md` and `usage()`.
- **New CLI option**: add it to the `cmd_*` argument parser, `usage()`, the README options table and `CHANGELOG.md`.
- **New agent**: add it to `ITER_SBX_KNOWN_AGENTS`, `sbx_agent_domains` and `sbx_agent_command` (`lib.sh`), `sbx_install_agent` (`agents.sh`), its pinned version in `versions.sh` and `tools/check-versions.sh`, and the README domains table. Give it only the domains it strictly needs.
- **Upgrade agent/Node versions**: run `tools/check-versions.sh`, paste into `versions.sh`, `make check`.
- **New guest file**: add it to the copy loop in `provision()` (`bin/iter-sbx`) and to `SHELL_FILES` in the `Makefile`.
- **Changes to generated proxy/firewall files**: edit the `sbx_render_*` functions in `lib.sh` and add assertions in the "Guest: rendered files" section of `tests/run.sh` (`provision.sh --render` writes them without root).

## Tests

- Use the helpers in `tests/run.sh`: `expect_ok`, `expect_fail "desc" "message fragment" cmd...`, `contains`, `lacks`.
- The `limactl` stub writes every call to `$STUB_LOG`, so assert on the exact `limactl` arguments.
- Every new validation needs an `expect_fail` test; every new option needs a test checking the `.conf` contents or the `limactl` call.
- Tests must not need Lima, a VM, network access or root (the nft syntax check is optional and skipped when `nft` is missing).

## Style

- Small functions; prefix shared helpers with `sbx_`, commands with `cmd_`.
- Errors go through `die` (stderr, exit 1); progress through `info` (CLI) or `step` (provisioning).
- User-facing messages and docs are in English, short and actionable (say what to run to fix the problem).
- Update `CHANGELOG.md` for user-visible changes. The version lives in `ITER_SBX_VERSION` in `bin/iter-sbx`.

## Don't

- Don't commit real values for `<github-user>` or the formula `sha256` unless asked (see `docs/release.md`).
- Don't report sandbox-escape findings in public issues or commits; follow `SECURITY.md`.
- Don't add dependencies on the Mac beyond Lima and what macOS ships.
