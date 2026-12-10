# Changelog

## 0.1.0 - unreleased

- `iter-sbx create`, `start`, `shell`, `update`, `stop`, `delete`, `list`.
- `iter-sbx start NAME -a AGENT` opens an agent in a sandbox by name, from any folder.
- Agent and Node.js versions pinned in `versions.sh`; Node.js and Claude Code checked against pinned SHA-256 checksums. `tools/check-versions.sh` prints newer versions.
- Setup is fail-closed: isolation is configured before agents are downloaded, the self-test failing stops setup, and the launcher is only installed when everything passed.
- Setup log saved in the VM at `/var/log/iter-sbx/provision.log`; `create`/`update` report failures clearly.
- Project folders whose path contains a line break are refused.
- `iter-sbx check`: self-test of every sandbox promise, run as the agent inside the real sandbox; also runs at the end of `create`/`update`.
- One Lima VM per project, mounting only the project folder.
- Agents: Claude Code, Codex CLI, Gemini CLI, GitHub Copilot CLI (all by default).
- `agent` user without sudo, tinyproxy domain allowlist, per-user nftables firewall, DNS blocked, bubblewrap.
- Rootless Docker for the VM user, empty and not reachable by the agent.
- The VM stops on its own when the last `start`/`shell` terminal closes (`--no-auto-stop` to disable).
- Parameters for CPUs, memory, disk, read-only mount, Rosetta, domains, ports, DNS and bubblewrap.
