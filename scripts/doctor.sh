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
[[ -f "$HOME/.config/git/local.inc" ]] || problem "no ~/.config/git/local.inc (git identity per company): scripts/copy-private.sh"
[[ -d "$HOME/github/peer.nvim" ]] || problem "peer.nvim is not here: scripts/copy-private.sh"

echo
if ((problems)); then echo "$problems to look at."; else echo "All good."; fi
