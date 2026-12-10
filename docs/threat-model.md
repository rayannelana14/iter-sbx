# Threat model

`iter-sbx` assumes the AI agent may be **tricked or wrong**: a prompt injection in a web page, an issue or a dependency can make it run commands you did not intend. The goal is to keep the damage inside the VM and the project folder.

## Protected

| Asset | How |
| --- | --- |
| Files on the Mac outside the project | Only the project folder is mounted (`--mount-only`); home and system folders are refused |
| SSH keys, cloud credentials, browser data | Never mounted |
| The VM itself (firewall, proxy, packages) | The agent runs as `agent`, without sudo, inside bubblewrap with `/usr` and `/etc` read-only |
| Network | The agent only reaches the proxy (allowlisted domains) and the local ports you allow; DNS is blocked |
| Docker and service containers | Docker belongs to your VM user; its socket does not exist inside the sandbox |
| The sandbox configuration | Stored on the Mac in `~/.config/iter-sbx`, outside the project |

## Not protected

| Risk | Why | What to do |
| --- | --- | --- |
| Data sent to an allowed domain | Exfiltration through an allowed API (e.g. a push to `github.com`) is still possible | Keep the allowlist short; do not put write tokens in the VM |
| Changes to the project folder | The agent can edit or delete any file in it | Commit before each session; review diffs |
| Code that runs later on the Mac | The agent can write `.git/hooks/*`, `.vscode/tasks.json`, build scripts, `package.json` scripts | Disable project hooks on the Mac (`git config --global core.hooksPath ~/.git-hooks-empty`); review those files |
| Agent logins | Tokens live in `/home/agent` inside the VM | Delete the VM to revoke local copies; prefer scoped tokens |
| Secrets in `/etc/iter-sbx/agent.env` | They are given to the agent on purpose | Use dev-only credentials |
| VM or hypervisor escape | A kernel or Lima/Virtualization.framework bug | Keep macOS and Lima updated |
| Services on allowed ports | The agent can use them with whatever credentials it has | Give it a limited database login, never `sa` |
| `--no-bwrap`, `--allow-dns` | They weaken the sandbox on purpose. With `--no-bwrap` the agent can also resolve DNS names through systemd-resolved's socket in `/run`, even with DNS blocked | Use only when needed; `iter-sbx check` reports both as warnings |

## Reporting

See [SECURITY.md](../SECURITY.md).
