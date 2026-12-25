#!/usr/bin/env bash
# Link every setting in stow/ into your home folder. Safe to run again at any time.
#
#   ./stow-all.sh             link; a file of yours that is different stays, and is listed
#   ./stow-all.sh --ask       the same, then ask whether to replace those files
#   ./stow-all.sh --replace   replace them; the old ones move to ~/.dotfiles-backup/<time>/
#   ./stow-all.sh --dry-run   only show what would happen
#   ./stow-all.sh fish git    only these packages
#
# Files are linked one by one, so programs can keep their own data (keys, history) next to
# them without it ending up in this repo. Only the folders in WHOLE are linked as a whole.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
source "$ROOT/scripts/detect-os.sh"
WHOLE=(.config/nvim .config/zellij .config/yazi)

# The private half (~/.dotfiles-private) links its own stow/ with this script, file by file:
# its files can go inside the folders above.
if [[ -n "${DOTFILES_STOW_ROOT:-}" ]]; then
  ROOT="$(cd "$DOTFILES_STOW_ROOT" && pwd -P)"
  WHOLE=()
fi
cd "$ROOT"

MODE=keep DRY=0 PKGS=()
for arg in "$@"; do
  case "$arg" in
  --ask) MODE=ask ;;
  --replace) MODE=replace ;;
  --dry-run | -n) DRY=1 ;;
  -h | --help) sed -n '2,12s/^# \{0,1\}//p' "$0"; exit 0 ;;
  -*) echo "Unknown option: $arg (see --help)" >&2; exit 2 ;;
  *) [[ -d "stow/$arg" ]] || { echo "No package stow/$arg" >&2; exit 2; }; PKGS+=("$arg") ;;
  esac
done

has() { command -v "$1" >/dev/null 2>&1; }

# Which packages make sense here. Naming a package yourself always links it.
wanted() {
  case "$1" in
  hosts) return 1 ;; # added below, per machine
  hypr | noctalia) has Hyprland || has hyprland ;;
  games) has steam ;;
  kitty | fish | flatpak) has "$1" ;;
  claude-tools) [[ -d /run/systemd/system && "$WSL" == 0 ]] ;; # /tmp is memory on CachyOS
  zsh | mise-tools) [[ "$PKG" != pacman ]] ;; # CachyOS has its own zsh setup and newer tools
  *) return 0 ;;
  esac
}

if ((${#PKGS[@]} == 0)); then
  for dir in stow/*/; do
    pkg="$(basename "$dir")"
    if wanted "$pkg"; then PKGS+=("$pkg"); fi
  done
  [[ -d stow/hosts/@common ]] && PKGS+=("hosts/@common")
  [[ -d "stow/hosts/$(uname -n)" ]] && PKGS+=("hosts/$(uname -n)")
  [[ "$WSL" == 1 && -d stow/hosts/wsl ]] && PKGS+=("hosts/wsl")
fi

BACKUP="$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)"
linked=0 already=0
different=()

# Swap the link in with one rename, so a running program never finds the file missing.
put_link() { # <source> <target>
  ((DRY)) && return 0
  local dir tmp
  dir="$(dirname "$2")"
  mkdir -p "$dir"
  case "$2" in "$HOME/.gnupg/"* | "$HOME/.ssh/"*) chmod 700 "$dir" ;; esac
  tmp="$dir/.link-$$-$(basename "$2")"
  ln -s "$(realpath -s --relative-to="$(realpath "$dir")" "$1")" "$tmp"
  mv -T "$tmp" "$2"
}

same_file() { [[ -f "$1" && -f "$2" && ! -L "$2" ]] && cmp -s "$1" "$2"; }

link_one() { # <source> <target>
  if [[ -e "$2" && "$(realpath "$2")" == "$(realpath "$1")" ]]; then
    already=$((already + 1))
  elif [[ ! -e "$2" ]] || same_file "$1" "$2"; then
    put_link "$1" "$2"
    linked=$((linked + 1))
  else
    different+=("$1|$2")
  fi
}

replace_all() {
  local pair src dst kept
  for pair in "${different[@]}"; do
    src="${pair%%|*}" dst="${pair#*|}" kept="$BACKUP/${pair#*"|$HOME/"}"
    mkdir -p "$(dirname "$kept")"
    if [[ -d "$dst" && ! -L "$dst" ]]; then
      mv -T "$dst" "$kept"
    else
      cp -aT "$dst" "$kept"
    fi
    put_link "$src" "$dst"
  done
  echo "Replaced ${#different[@]}. The old files are in $BACKUP"
}

for pkg in "${PKGS[@]}"; do
  base="$ROOT/stow/$pkg" skip=()
  for dir in "${WHOLE[@]}"; do
    [[ -d "$base/$dir" ]] || continue
    link_one "$base/$dir" "$HOME/$dir"
    skip+=(-path "$base/$dir" -prune -o)
  done
  while IFS= read -r -d '' src; do
    link_one "$src" "$HOME/${src#"$base"/}"
  done < <(find "$base" "${skip[@]}" \( -type f -o -type l \) -print0 | sort -z)
done

((DRY)) && echo "Dry run, nothing changed."
echo "Packages: ${PKGS[*]}"
echo "Linked: $linked   already linked: $already   different: ${#different[@]}"
((${#different[@]})) || exit 0

echo "These already exist and are different:"
for pair in "${different[@]}"; do echo "  ~/${pair#*"|$HOME/"}"; done
((DRY)) && exit 0

if [[ "$MODE" == ask && -t 0 ]]; then
  read -rp "Replace them with the ones from this repo? The old ones are kept in ~/.dotfiles-backup. [y/N] " answer
  [[ "$answer" == [yY]* ]] && MODE=replace
fi
if [[ "$MODE" == replace ]]; then
  replace_all
else
  echo "They were left alone. ./stow-all.sh --replace switches them."
fi
