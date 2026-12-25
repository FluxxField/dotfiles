#!/usr/bin/env bash
# The one command for a new machine (CachyOS / Arch, Ubuntu, WSL, macOS). On Windows: install.ps1.
#
#   curl -fsSL https://raw.githubusercontent.com/FluxxField/dotfiles/main/install.sh | bash
#   curl -fsSL https://raw.githubusercontent.com/FluxxField/dotfiles/main/install.sh | bash -s -- --games
#
# It gets git, puts this repo in ~/.dotfiles, and runs bootstrap.sh with the same options.
set -euo pipefail

main() {
  local repo="${DOTFILES_REPO:-https://github.com/FluxxField/dotfiles.git}" dir="$HOME/.dotfiles"

  case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*) # Git Bash on Windows
    exec powershell.exe -NoProfile -ExecutionPolicy Bypass -Command \
      "irm https://raw.githubusercontent.com/FluxxField/dotfiles/main/install.ps1 | iex"
    ;;
  esac
  [[ "$EUID" != 0 ]] || { echo "Run this as yourself, without sudo." >&2; exit 1; }

  if ! command -v git >/dev/null; then
    if command -v pacman >/dev/null; then sudo pacman -Syu --needed git
    elif command -v apt-get >/dev/null; then sudo apt-get update && sudo apt-get install -y git
    else echo "Install git first, then run this again." >&2; exit 1; fi
  fi

  if [[ -d "$dir/.git" ]]; then
    git -C "$dir" pull --ff-only || echo "Could not update ~/.dotfiles, going on with what is there." >&2
  elif [[ -e "$dir" ]]; then
    echo "Using the ~/.dotfiles that is already here."
  else
    git clone "$repo" "$dir"
  fi

  # Piped into bash, our input is this script, so questions have to come from the terminal.
  if [[ ! -t 0 ]] && { : </dev/tty; } 2>/dev/null; then
    exec "$dir/bootstrap.sh" "$@" </dev/tty
  fi
  exec "$dir/bootstrap.sh" "$@"
}

main "$@"
