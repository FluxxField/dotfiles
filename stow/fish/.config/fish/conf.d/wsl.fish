# Only on Windows (WSL), the same as in .zshrc.
status is-interactive; or exit
string match -qi '*microsoft*' < /proc/version; or exit

set -gx BROWSER "/mnt/c/Program Files/Google/Chrome/Application/chrome.exe"
set -gx GPG_TTY (tty)
# Windows Terminal shows full colour but does not say so.
set -q WT_SESSION; and set -gx COLORTERM truecolor

# One shared ssh agent on a fixed socket, so the passphrase is asked once.
if test -f ~/.ssh/id_ed25519
    set -gx SSH_AUTH_SOCK ~/.ssh/agent.sock
    ssh-add -l >/dev/null 2>&1
    if test $status -eq 2 # no agent answers
        command rm -f $SSH_AUTH_SOCK
        ssh-agent -c -a $SSH_AUTH_SOCK | source >/dev/null
    end
    ssh-add -l >/dev/null 2>&1; or ssh-add ~/.ssh/id_ed25519
end
