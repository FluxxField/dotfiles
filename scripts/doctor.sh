#!/usr/bin/env bash
# What is missing on this machine? Changes nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/detect-os.sh
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$HOME/.cargo/bin:$PATH"

problems=0
problem() { echo "  - $*"; problems=$((problems + 1)); }
has() { command -v "$1" >/dev/null 2>&1; }

echo "Programs"
for tool in nvim zellij git gh mise lazygit delta atuin yazi zoxide eza bat rg fzf dust duf hyperfine btm just bacon jq claude; do
  has "$tool" || problem "$tool is missing"
done
has fd || has fdfind || problem "fd is missing"
if [[ "$PKG" == pacman ]]; then
  has kitty || problem "kitty is missing"
fi

has fish || problem "fish is missing"
[[ "$(getent passwd "$(id -un)" | cut -d: -f7)" == */fish ]] || problem "the login shell is not fish yet: ./bootstrap.sh changes it"

[[ -d "$HOME/.local/lib/claude-ts-lsp/server/node_modules/typescript-language-server" ]] && has gopls &&
  rust-analyzer --version >/dev/null 2>&1 ||
  problem "a language server for Claude Code is missing: scripts/install-language-servers.sh"

echo "Settings"
while IFS= read -r line; do
  case "$line" in
  "  ~/"*) problem "${line#  } is not the one from this repo" ;;
  "Linked: 0 "*) ;;
  "Linked: "*) problem "some settings are not linked yet: ./stow-all.sh" ;;
  esac
done < <(bash stow-all.sh --dry-run)
[[ "$(fc-list 2>/dev/null)" == *"VictorMono Nerd Font"* ]] || [[ "$WSL" == 1 ]] || problem "the Victor Mono font is missing: scripts/install-fonts.sh"
[[ -f "$HOME/.local/state/nvim/kitty-colors.conf" ]] || problem "no colours yet: open Neovim once"
[[ -f "$HOME/.config/git/local.inc" ]] || problem "no ~/.config/git/local.inc (git identity per company): scripts/private.sh"
[[ -d "$HOME/github/peer.nvim" ]] || problem "peer.nvim is not here: scripts/copy-private.sh"

echo "Saved to GitHub"
unsaved() { # <folder> <name>
  local n
  [[ -e "$1/.git" ]] || { problem "$2 is not a git folder: run install.sh again"; return 0; }
  n="$(git -C "$1" status --porcelain | wc -l)"
  ((n == 0)) || problem "$2: $n changed files are not saved yet: make save"
  n="$(git -C "$1" rev-list --count '@{u}..HEAD' 2>/dev/null || echo 0)"
  ((n == 0)) || problem "$2: $n commits are not on GitHub yet: make save"
}
unsaved . "the public half"
[[ "$(git config core.hooksPath)" == .githooks ]] || problem "pushes are not checked for private names: git config core.hooksPath .githooks"
private="${DOTFILES_PRIVATE_DIR:-$HOME/.dotfiles-private}"
if [[ -d "$private/.git" ]]; then
  unsaved "$private" "the private half"
  while IFS= read -r line; do
    [[ "$line" == "  ~/"* ]] && problem "${line#  } is not the one from the private half: scripts/private.sh --replace"
  done < <(DOTFILES_STOW_ROOT="$private" bash stow-all.sh --dry-run)
  if [[ "$(uname -n)" == "$(cat "$private/mirror-host")" ]]; then # the machine that saves it every day
    IFS=$'\t' read -r state when what <"$HOME/.local/state/dotfiles/private-save" 2>/dev/null || state=never
    [[ "$state" == ok ]] || problem "the last private save: $state ${what:-}"
    [[ "$state" != ok ]] || (($(date +%s) - when < 3 * 86400)) || problem "the private half was last saved more than 3 days ago"
  fi
  [[ -L "$HOME/.claude" ]] || problem "Claude Code is not set up with its accounts: close it, then scripts/private.sh"
  has cca || problem "cca is missing: scripts/private.sh"
  # On in the shared settings, but never installed here.
  while IFS= read -r plugin; do
    [[ -z "$plugin" ]] || problem "Claude Code plugin $plugin is not installed: scripts/private.sh"
  done < <(
    jq -r --argjson have "$(cat "$HOME/.claude-shared/plugins/installed_plugins.json" 2>/dev/null || echo '{}')" '.enabledPlugins | to_entries[]
      | select(.value) | .key | select([$have.plugins[.][]? | select(.scope == "user")] == [])' \
      "$HOME/.claude-shared/settings.json"
  )
else
  problem "the private half is not here: scripts/private.sh"
fi

echo "In neither half"
# Settings nobody manages. Known ones are listed, by name, in the two not-managed files.
known="$(cat packages/not-managed.txt "$private/not-managed.txt" 2>/dev/null | sed 's/#.*//' | grep -v '^[[:space:]]*$' || true)"
while IFS= read -r path; do
  skip=0
  while IFS= read -r glob; do
    # shellcheck disable=SC2053 -- the list holds patterns
    [[ -n "$glob" && "$path" == $glob ]] && { skip=1; break; }
  done <<<"$known"
  ((skip)) || problem "~/$path: add it to a half, or to a not-managed.txt"
done < <(
  cd "$HOME"
  for path in .config/* .local/bin/*; do
    [[ -L "$path" ]] && continue
    [[ -d "$path" && -n "$(find "$path" -type l -lname '*.dotfiles*' -print -quit 2>/dev/null)" ]] && continue
    [[ -e "$path" ]] && echo "$path"
  done
)

echo
if ((problems)); then echo "$problems to look at."; else echo "All good."; fi
