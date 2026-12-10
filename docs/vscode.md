# Using iter-sbx with VS Code

VS Code runs on the Mac and edits the project folder; the agent runs in the VM. The folder has the same path on both sides, so changes show up immediately.

## Terminal profile

In **Preferences: Open User Settings (JSON)** (user settings, never the project's `.vscode/`):

```json
"terminal.integrated.profiles.osx": {
  "Agent sandbox (Claude)": {
    "path": "/opt/homebrew/bin/iter-sbx",
    "args": ["start", "claude"]
  }
}
```

On an Intel Mac the path is `/usr/local/bin/iter-sbx`.

## Risks to watch

The project folder is the only place on the Mac the agent can write to, so it is the path it could use to run code outside the sandbox.

| Risk | What to do |
| --- | --- |
| `.vscode/settings.json`, `tasks.json`, `launch.json` changed to run commands | Keep terminal profiles in user settings; review any change under `.vscode/` |
| Git hooks in `.git/hooks/` run by your `git commit` on the Mac | `mkdir -p ~/.git-hooks-empty && git config --global core.hooksPath ~/.git-hooks-empty` |
| An agent extension running on the Mac | Agent extensions run on the Mac, without the sandbox. Use the terminal with `iter-sbx start` |

Workflow: commit, start the agent, review the changes in Source Control before the next commit.
