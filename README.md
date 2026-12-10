# iter-sbx

Sandboxed Lima VMs for AI coding agents on macOS.

`iter-sbx` gives each project its own Linux VM where an AI coding agent (Claude Code, Codex CLI, Gemini CLI or GitHub Copilot CLI) can run unattended without reaching the rest of your Mac.

```bash
iter-sbx create --name shop --mount ~/projects/shop --allow-port 1433,5672
cd ~/projects/shop
iter-sbx start claude
```

`start` boots the VM if needed and opens the agent directly, already inside the sandbox. When the last terminal of that sandbox closes, the VM shuts down on its own.

![iter-sbx demo: inside the sandbox the agent has no sudo, cannot write to /etc, reaches only allowed domains and cannot resolve DNS](.github/assets/demo.gif)

> **Status: 0.1, early.** The building blocks were tested by hand on macOS + Lima 2.x; the full `create` flow still needs more real-world runs. Read the [threat model](docs/threat-model.md) before trusting it with anything important.

## What the sandbox does

| Layer | What it does | Protects against |
| --- | --- | --- |
| Lima VM, one per project | Only the project folder is mounted from the Mac | Reading your files, SSH keys and credentials |
| `agent` user without sudo | The agent never gets root in the VM | The agent turning off the firewall or proxy |
| Proxy with a domain allowlist (tinyproxy) | Only the agent's API/login domains plus the ones you allow | Downloading payloads, sending data to arbitrary sites |
| Per-user firewall (nftables) | The agent can only reach the proxy and the local ports you allow; DNS blocked | Tools that ignore the proxy, DNS exfiltration |
| bubblewrap | Hides the rest of the VM and other processes from the agent | The agent tampering with the VM |
| Docker for you, not for the agent | Docker Engine (rootless, empty) belongs to your VM user | The agent controlling containers or escaping through Docker |

## Install

```bash
brew install rayannelana14/tap/iter-sbx
```

Requirements: macOS 13+, [Lima](https://lima-vm.io) 2.x (installed by Homebrew as a dependency).

## Commands

| Command | What it does |
| --- | --- |
| `iter-sbx create --name NAME --mount DIR [options]` | Create the VM and configure the sandbox |
| `iter-sbx start [AGENT]` | Start the VM if needed and open the agent in the sandbox |
| `iter-sbx start NAME [-a AGENT]` | Same, choosing the sandbox by name, from any folder (the agent opens in the project folder) |
| `iter-sbx shell` | Admin shell in the VM (your user, **not** sandboxed): Docker, services, debugging |
| `iter-sbx update [options]` | Change agents, network or security settings and re-apply |
| `iter-sbx check [NAME]` | Re-run the self-test in the VM: checks every promise below, changes nothing |
| `iter-sbx stop` | Stop the VM |
| `iter-sbx delete --name NAME` | Delete the VM and its configuration (the project folder is not touched) |
| `iter-sbx list` | List sandboxes |

Without `--name`, `start`, `shell`, `update` and `stop` use the sandbox that mounts the current folder (or any folder above it).

### Automatic stop

Every `iter-sbx start` and `iter-sbx shell` counts as an open session. When the **last** one closes (`exit`, `Ctrl+D` or closing the terminal window), the VM is stopped in the background, so it does not keep using memory and battery. Containers with `restart: unless-stopped` come back on the next `start`.

Sessions opened outside iter-sbx (`limactl shell`, an SSH connection from VS Code) are not counted. To keep the VM running: `iter-sbx update --no-auto-stop` (or `--no-auto-stop` on `create`).

`AGENT` is `claude`, `codex`, `gemini` or `copilot`. It is optional when the sandbox has a single agent. For example, `iter-sbx start shop -a claude` opens Claude Code in the `shop` sandbox from any terminal. `iter-sbx start bash` opens a shell **inside** the sandbox, as the agent sees it.

## Options

| Option | Default | Description |
| --- | --- | --- |
| `-n, --name NAME` | required | Sandbox and VM name: lowercase letters, numbers, hyphens |
| `-m, --mount DIR` | required | Project folder to mount. Your home folder and system folders are refused |
| `--cpus N` | `4` | VM CPUs |
| `--memory GB` | `8` | VM memory |
| `--disk GB` | `50` | VM disk |
| `--read-only` | off | Mount the project read-only |
| `--no-rosetta` | on (Apple Silicon) | Rosetta lets the VM run amd64 images, e.g. SQL Server |
| `--no-auto-stop` | auto-stop on | Keep the VM running after its last terminal closes |
| `-a, --agent LIST` | all four | `claude,codex,gemini,copilot`; repeatable |
| `--allow-domain LIST` | none | Extra domains the agent may reach through the proxy (subdomains included) |
| `--allow-port LIST` | none | Local ports the agent may connect to, e.g. `1433,5672,5055` or `10000-10002` |
| `--allow-dns` | blocked | Let the agent make DNS queries |
| `--no-bwrap` | on | Run without bubblewrap (less isolation; only if bwrap cannot run) |

`update` also accepts `--reset-domains`, `--reset-ports`, `--upgrade-agents` (reinstall the agents), `--bwrap`, `--block-dns` and `--auto-stop` / `--no-auto-stop`. CPU, memory and disk are changed with `limactl edit NAME` while the VM is stopped.

The configuration of each sandbox lives on the Mac in `~/.config/iter-sbx/NAME.conf`, outside the project folder, so the agent cannot change its own permissions.

## Agent versions

Node.js, Claude Code, Codex, Gemini CLI and Copilot CLI are installed at the exact versions pinned in [`libexec/iter-sbx/guest/versions.sh`](libexec/iter-sbx/guest/versions.sh). Node.js and Claude Code are also checked against pinned SHA-256 checksums. To upgrade, run `tools/check-versions.sh`, paste its output into `versions.sh`, run `make check`, then `iter-sbx update` on each sandbox.

## Setup log and self-test

`create` and `update` end with a self-test that runs as the agent, inside the real sandbox, and checks what this README promises: the agent can write to the project (or cannot, with `--read-only`), every agent starts, it cannot use sudo or write to `/usr/local` and `/etc`, cannot see the rest of the VM, cannot reach Docker, reaches the internet only through the proxy and only for allowed domains, and cannot resolve DNS names. If any check fails, setup fails and the agent cannot be started until it is fixed. Run it again at any time with `iter-sbx check`. The output of the last run is saved in the VM at `/var/log/iter-sbx/provision.log` (the previous one in `provision.log.1`).

## Domains each agent gets

| Agent | Domains (subdomains included) |
| --- | --- |
| claude | `anthropic.com`, `claude.ai`, `claude.com` |
| codex | `openai.com`, `chatgpt.com` |
| gemini | `googleapis.com`, `accounts.google.com` |
| copilot | `github.com`, `githubcopilot.com`, `githubusercontent.com` |

Package registries are not allowed by default. For a .NET project, for example: `iter-sbx update --allow-domain api.nuget.org`.

## Services: databases, queues, emulators

Docker comes empty and belongs to your user in the VM. Run your services there and allow only their ports:

```bash
iter-sbx shell                     # admin shell in the VM
mkdir -p ~/services && cd ~/services
# write your compose.yaml, publishing ports on 127.0.0.1 only, e.g. "127.0.0.1:1433:1433"
docker compose up -d
exit
iter-sbx update --allow-port 1433,5672,5300
```

Lima forwards these ports to `localhost` on the Mac, so your own tools (SSMS, Azure Data Studio, a browser for the APIs the agent starts) work from the Mac too.

To give the agent dev-only credentials (for example `SQLCMDPASSWORD`), add `KEY=value` lines to `/etc/iter-sbx/agent.env` inside the VM (`sudo nano /etc/iter-sbx/agent.env`). They are passed to the agent's environment on every `start`. Never put production secrets there: the agent can read them.

## Working with VS Code

Open the project on the Mac as usual and run `iter-sbx start claude` in the integrated terminal. The agent edits the files in the VM; VS Code sees the changes immediately. See [docs/vscode.md](docs/vscode.md) for a terminal profile and the risks to watch (`.vscode/`, git hooks).

## Documentation

- [Threat model](docs/threat-model.md): what is and is not protected
- [Troubleshooting](docs/troubleshooting.md)
- [VS Code](docs/vscode.md)
- [Releasing and the Homebrew tap](docs/release.md)

## License

[Apache-2.0](LICENSE)
