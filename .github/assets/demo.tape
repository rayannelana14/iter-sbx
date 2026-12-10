# Demo GIF for the README, recorded with VHS (https://github.com/charmbracelet/vhs).
#
# Records a real session, so run it on the Mac with a working sandbox:
#   brew install vhs
#   mkdir -p ~/iter-sbx-demo
#   iter-sbx create --name demo --mount ~/iter-sbx-demo --agent claude
#   vhs .github/assets/demo.tape          (from the repository root)
#
# Output: .github/assets/demo.gif (for the README) and demo.gif in the root
# (local preview only, git-ignored). Re-record it when the CLI output changes.

Output .github/assets/demo.gif
Output demo.gif

Require iter-sbx

Set Shell "bash"
Set FontSize 16
Set Width 1100
Set Height 600
Set Padding 20
Set Theme "Catppuccin Mocha"
Set TypingSpeed 45ms

# Short prompt on the Mac, and boot the VM off camera so the GIF doesn't wait for it.
Hide
Type "export PS1='mac$ '" Enter
Type "limactl start demo >/dev/null 2>&1; clear" Enter
Wait@180s /mac\$/
Show

Type "iter-sbx list" Sleep 300ms Enter
Sleep 2s

# A shell inside the sandbox, exactly as the agent sees it.
Type "iter-sbx start demo -a bash" Sleep 300ms Enter
Wait@60s /agent@/
Hide
Type "export PS1='agent$ '; clear" Enter
Wait /agent\$/
Show

Type "whoami" Sleep 300ms Enter
Sleep 1500ms

Type "sudo -n true" Sleep 300ms Enter
Sleep 2s

Type "touch /etc/pwned" Sleep 300ms Enter
Sleep 2s

Type "# allowed: the agent's API, through the proxy" Enter
Type "curl -s -o /dev/null -w '%{http_code}\n' https://api.anthropic.com" Sleep 300ms Enter
Sleep 3s

Type "# anything else is blocked" Enter
Type "curl -sI https://example.com | head -1" Sleep 300ms Enter
Sleep 3s

Type "getent hosts example.com || echo 'DNS blocked'" Sleep 300ms Enter
Sleep 3s

Type "exit" Sleep 300ms Enter
Sleep 1s
