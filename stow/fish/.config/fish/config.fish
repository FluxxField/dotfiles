# CachyOS brings aliases and a greeting. Elsewhere, the ones we use from it.
if test -f /usr/share/cachyos-fish-config/cachyos-config.fish
    source /usr/share/cachyos-fish-config/cachyos-config.fish
else if status is-interactive
    function fish_greeting
        command -q fastfetch; and fastfetch
    end
    if command -q eza
        alias ls='eza -al --color=always --group-directories-first --icons=always'
        alias la='eza -a --color=always --group-directories-first --icons=always'
        alias ll='eza -l --color=always --group-directories-first --icons=always'
        alias lt='eza -aT --color=always --group-directories-first --icons=always'
    end
    alias ..='cd ..'
    alias ...='cd ../..'
    alias ....='cd ../../..'
end

alias n=nvim
alias v=nvim
alias vim=nvim

# Default editor. Read by git, systemctl edit, crontab, and most CLI tools.
# Note this is unrelated to the EDITOR variable in the Hyprland dots.
set -gx EDITOR nvim
set -gx VISUAL nvim

# zoxide: `z <partial>` jumps to a frecent directory, `zi` opens a picker.
# Installs a prompt hook, so keep it near the end of this file.
if status is-interactive; and command -q zoxide
    zoxide init fish | source
end

# mise: per-project tool versions, driven by mise.toml / .tool-versions.
# This activation is what puts the shims on PATH; installing mise alone does nothing.
if status is-interactive; and command -q mise
    mise activate fish | source
end

# cca: route `claude` through the account switcher instead of launching the raw
# binary. `claude` picks the account from the cwd (see `cca route`), `claude <account>`
# forces one. Defines a function only, so it costs nothing at shell startup.
if test -f ~/.claude-shared/shell-integration.fish
    source ~/.claude-shared/shell-integration.fish
end
