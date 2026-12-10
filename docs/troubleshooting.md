# Troubleshooting

Run diagnostics in the VM with `iter-sbx shell`. The log of the last `create`/`update` is in `/var/log/iter-sbx/provision.log` (`sudo cat` it).

| Symptom | Cause | Fix |
| --- | --- | --- |
| `iter-sbx-run: command not found` on `start` | Setup never finished (the launcher is only installed when it succeeds) | `iter-sbx update --name NAME` and read the error it prints |
| `SECURITY: ... firewall is not working` or `... allowlist is not working` during setup | The self-test found the agent could get around the proxy | Do not use the sandbox. Check `sudo nft list table inet iter_sbx_agent` and `cat /etc/tinyproxy/filter`, then open an issue |
| `checksum mismatch` during setup | A download did not match the checksum pinned in `versions.sh` | Retry; if it persists, do not bypass it: check `tools/check-versions.sh` output and the upstream release |
| `no sandbox mounts this folder` | You are outside the project folder | `cd` into the project, or pass `--name` |
| `bubblewrap cannot create a sandbox` during create | Ubuntu restricts unprivileged user namespaces with AppArmor | Check `sudo dmesg \| grep -i apparmor`; open an issue with the output. As a last resort: `iter-sbx update --no-bwrap` |
| The agent cannot log in or call its API | A domain it needs is not in the allowlist | Find the blocked host in `sudo journalctl -u tinyproxy` and `iter-sbx update --allow-domain HOST` |
| A tool fails with DNS errors | It ignores the proxy and resolves names itself | Prefer tools that honor `HTTPS_PROXY`; if unavoidable, `iter-sbx update --allow-dns` |
| The agent cannot reach a database or API | Its port is not allowed | `iter-sbx update --allow-port PORT` |
| tinyproxy fails with `filter file: Permission denied` | AppArmor profile | `iter-sbx update` re-applies the AppArmor rule |
| `docker: Cannot connect to the Docker daemon` as the agent | Expected: the agent has no Docker | Run Docker from `iter-sbx shell` |
| Same error as your user | The rootless daemon is stopped | `systemctl --user start docker` |
| A port forwarded to the Mac does not open | Another app uses it on the Mac (AirPlay uses 5000 and 7000) | Use another port |
| `instance ... does not exist` | The Lima VM was deleted outside iter-sbx | `iter-sbx delete --name NAME --yes` and create again |

Useful commands inside the VM:

```bash
systemctl status tinyproxy --no-pager
sudo journalctl -u tinyproxy -n 50 --no-pager
sudo nft list table inet iter_sbx_agent
cat /etc/tinyproxy/filter
cat /etc/iter-sbx/sbx.conf
```
