# Contributing

- `make check` runs shellcheck and the test suite (no Lima needed: `limactl` is stubbed).
- The CLI (`bin/iter-sbx`) must keep working with the Bash 3.2 that ships with macOS.
- Guest scripts (`libexec/iter-sbx/guest/`) run on Ubuntu inside the VM and must stay idempotent: `iter-sbx update` runs them again.
- Anything that widens what the agent can reach must be opt-in and documented in `docs/threat-model.md`.
