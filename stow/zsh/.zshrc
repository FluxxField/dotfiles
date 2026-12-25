export ZDOTDIR="$HOME"
export EDITOR="nvim"
export PATH="$HOME/.local/bin:$PATH"
export ZSH="$HOME/.oh-my-zsh"

ZSH_THEME=""

zstyle ':completion:*' matcher-list 'm:{a-z}={A-Z}'
zstyle ':omz:update' mode auto

ENABLE_CORRECTION="true"

plugins=(
  git
  zsh-autosuggestions
  zsh-syntax-highlighting
)

[ -f "$ZSH/oh-my-zsh.sh" ] && source "$ZSH/oh-my-zsh.sh"

# Pane titles: the last two folders, with the machine's name only over ssh.
ZSH_THEME_TERM_TITLE_IDLE="${SSH_CONNECTION:+%m:}%(3~|%2~|%~)"

# Load dotfiles env overrides (create/edit ~/.config/dotfiles/env.sh)
if [ -f "$HOME/.config/dotfiles/env.sh" ]; then
  . "$HOME/.config/dotfiles/env.sh"
fi

# mise activation
if command -v mise >/dev/null 2>&1; then
  eval "$(mise activate zsh)"
fi

# fzf keybindings
if [ -f /usr/share/doc/fzf/examples/key-bindings.zsh ]; then
  source /usr/share/doc/fzf/examples/key-bindings.zsh
fi

# Aliases
alias n="nvim"
alias vim="nvim"
alias v="nvim"
command -v fd >/dev/null 2>&1 || alias fd="fdfind" # Ubuntu's name for it
alias ls="eza"
alias la="eza -a"
alias ll="eza -l"

bindkey '^I' complete-word         # tab | complete
bindkey '^[[Z' autosuggest-execute # shift + tab | autosuggest
ZSH_AUTOSUGGEST_CLEAR_WIDGETS+=(buffer-empty bracketed-paste accept-line push-line-or-edit)
ZSH_AUTOSUGGEST_STRATEGY=(history completion)
ZSH_AUTOSUGGEST_USE_ASYNC=true

export LC_ALL="en_US.UTF-8"
export EDITOR="nvim"
export PATH="$PATH:/opt/nvim/"

# SSH
# One shared agent on a fixed socket; start it only if none is answering,
# and only prompt for the passphrase if the key isn't loaded yet (once per boot).
if [ -f ~/.ssh/id_ed25519 ]; then
  export SSH_AUTH_SOCK="$HOME/.ssh/agent.sock"
  ssh-add -l >/dev/null 2>&1
  if [ $? -eq 2 ]; then  # 2 = no agent reachable
    rm -f "$SSH_AUTH_SOCK"
    eval "$(ssh-agent -s -a "$SSH_AUTH_SOCK")" >/dev/null
  fi
  ssh-add -l >/dev/null 2>&1 || ssh-add ~/.ssh/id_ed25519
fi

# GPG
export GPG_TTY=$(tty)
gpgconf --launch gpg-agent

[ -f ~/.fzf.zsh ] && source ~/.fzf.zsh

# WSL tweaks
if grep -qi microsoft /proc/version 2>/dev/null; then
  export BROWSER="/mnt/c/Program Files/Google/Chrome/Application/chrome.exe"
  # Windows Terminal shows full colour but does not say so.
  if [ -n "$WT_SESSION" ]; then export COLORTERM=truecolor; fi
fi

# Run startup checks/upgrades (cached) + fastfetch on interactive TTYs
if [ -t 1 ] && [ -x "$HOME/.dotfiles/scripts/startup.sh" ]; then
  "$HOME/.dotfiles/scripts/startup.sh" --auto || true
fi

command -v starship >/dev/null 2>&1 && eval "$(starship init zsh)"
command -v zoxide >/dev/null 2>&1 && eval "$(zoxide init zsh)"

# atuin: searchable history on Ctrl+r (after fzf, which binds it too)
if command -v atuin >/dev/null 2>&1; then
  eval "$(atuin init zsh)"
fi

# yazi: `y` opens it, and quitting with q leaves the shell in the folder you ended up in
if command -v yazi >/dev/null 2>&1; then
  y() {
    local file="$(mktemp -t yazi-cwd.XXXXXX)" folder
    command yazi "$@" --cwd-file="$file"
    folder="$(command cat -- "$file")"
    if [ -n "$folder" ] && [ "$folder" != "$PWD" ]; then builtin cd -- "$folder"; fi
    command rm -- "$file"
  }
fi
