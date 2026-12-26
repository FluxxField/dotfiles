#!/usr/bin/env bash
# Set up a machine: packages, fonts, settings, editor, services. Safe to run again.
#
#   ./bootstrap.sh              on CachyOS / Arch, Ubuntu, WSL (and Windows around it) or macOS
#   ./bootstrap.sh --games      also Steam and the game tools       (CachyOS)
#   ./bootstrap.sh --aur        also the apps in aur.txt            (CachyOS)
#   ./bootstrap.sh --replace    replace existing settings without asking (they are backed up)
#   ./bootstrap.sh --yes        no questions: packages get the default answer, your settings stay
#   ./bootstrap.sh --dry-run    show what would be installed and linked
#
# Run it as yourself, not with sudo: it asks for your password when it needs it.
# A step that fails is listed at the end, and the other steps still run.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source scripts/detect-os.sh

GAMES=0 AUR=0 DRY=0 LINK=ask
for arg in "$@"; do
  case "$arg" in
  --games) GAMES=1 ;;
  --aur) AUR=1 ;;
  --replace) LINK=replace ;;
  --yes) export DOTFILES_YES=1 ;;
  --dry-run) DRY=1 ;;
  -h | --help) sed -n '2,13s/^# \{0,1\}//p' "$0"; exit 0 ;;
  *) echo "Unknown option: $arg (see --help)" >&2; exit 2 ;;
  esac
done
[[ "${DOTFILES_YES:-0}" == 1 && "$LINK" == ask ]] && LINK=keep
[[ "$EUID" != 0 ]] || { echo "Run this as yourself, without sudo." >&2; exit 1; }

export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"
has() { command -v "$1" >/dev/null 2>&1; }
failed=()
step() { # <name> <command...>
  echo
  echo "== $1"
  "${@:2}" || { failed+=("$1"); echo "!! $1 did not finish, going on." >&2; }
}

# --- what each step does -------------------------------------------------------------------
pacman_groups=(terminal dev)
if [[ "$PKG" == pacman ]]; then
  if [[ "$WSL" == 0 ]] && { has Hyprland || pacman -Si cachyos-hypr-noctalia >/dev/null 2>&1; }; then pacman_groups+=(desktop); fi
  if [[ "$WSL" == 0 ]] && compgen -G '/sys/class/power_supply/BAT*' >/dev/null; then
    pacman_groups+=(laptop)
    grep -qi asus /sys/class/dmi/id/sys_vendor 2>/dev/null && pacman_groups+=(laptop-asus)
  fi
  ((GAMES)) && pacman_groups+=(games)
fi

aur_apps() {
  has paru || { echo "paru is missing" >&2; return 1; }
  sed 's/#.*//' packages/pacman/aur.txt | grep -v '^[[:space:]]*$' | xargs -o paru -S --needed
}

flatpak_apps() {
  flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
  xargs -a packages/flatpak.txt flatpak install --user -y flathub
}

# Programs, fonts and Windows Terminal on the Windows around this WSL.
windows_side() {
  local ps
  ps="$(command -v powershell.exe || true)" # not in PATH when /etc/wsl.conf keeps Windows out of it
  [[ -n "$ps" ]] || ps="$(wslpath -u 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe')"
  [[ -x "$ps" ]] || { echo "PowerShell was not found" >&2; return 1; }
  "$ps" -NoProfile -ExecutionPolicy Bypass -File "$(wslpath -w "$PWD/scripts/win/setup.ps1")" "$@"
}

link_settings() {
  case "$LINK" in
  keep) bash stow-all.sh ;;
  *) bash stow-all.sh "--$LINK" ;;
  esac
}

# Copied, not linked: the program rewrites these itself.
seed_files() {
  local src dst answer files=()
  mapfile -t files < <(find seed -type f)
  for src in "${files[@]}"; do
    dst="$HOME/${src#seed/}" answer=n
    if [[ -e "$dst" ]]; then
      cmp -s "$src" "$dst" && continue
      [[ "$LINK" == replace ]] && answer=y
      [[ "$LINK" == ask && -t 0 ]] && read -rp "Replace ~/${src#seed/} with the one from this repo? The old one is kept next to it. [y/N] " answer
      [[ "$answer" == [yY]* ]] || { echo "~/${src#seed/} left alone"; continue; }
      cp -a "$dst" "$dst.before-$(date +%Y%m%d-%H%M%S)"
    fi
    mkdir -p "$(dirname "$dst")" && cp "$src" "$dst" && echo "copied ~/${src#seed/}"
  done
}

ubuntu_extras() {
  bash scripts/ohmyzsh-install.sh
  has nvim || bash scripts/nvim-manager.sh use stable
  has lazygit || bash scripts/install-lazygit.sh
  has starship || curl -fsSL https://starship.rs/install.sh | sh -s -- -y
  has zellij || cargo-binstall -y --install-path "$HOME/.local/bin" zellij
  has tailscale || curl -fsSL https://tailscale.com/install.sh | sh
}

# The same shell everywhere. DOTFILES_SHELL=zsh ./bootstrap.sh keeps zsh.
login_shell() {
  local name="${DOTFILES_SHELL:-fish}" path me
  me="$(id -un)"
  [[ "$(getent passwd "$me" | cut -d: -f7)" == */"$name" ]] && { echo "already $name"; return 0; }
  path="$(grep -m1 "/$name\$" /etc/shells)" || { path="$(command -v "$name")" && echo "$path" | sudo tee -a /etc/shells; }
  sudo chsh -s "$path" "$me"
}

private_settings() {
  git config core.hooksPath .githooks # checks every push of this public repo for private names
  if [[ "$LINK" == replace ]]; then bash scripts/private.sh --replace; else bash scripts/private.sh; fi
}

claude_code() { has claude || curl -fsSL https://claude.ai/install.sh | bash; }

# Installs the plugins at the versions in lazy-lock.json. The first start only knows part of the
# plugins and drops the other versions from that file, so put it back before the second one.
# The first real start then writes the colours for kitty, delta and Claude Code.
neovim_plugins() {
  local log="$HOME/.cache/dotfiles/neovim-plugins.log" lock="$PWD/stow/nvim/.config/nvim/lazy-lock.json" pinned ok=0
  mkdir -p "$(dirname "$log")"
  pinned="$(mktemp)"
  cp "$lock" "$pinned"
  echo "Downloading and building, this takes a minute or two (details: $log)"
  nvim --headless "+Lazy! install" +qa >"$log" 2>&1 || true
  cp "$pinned" "$lock"
  nvim --headless "+Lazy! restore" +qa >>"$log" 2>&1 || ok=1
  cp "$pinned" "$lock"
  rm "$pinned"
  ((ok == 0)) || { tail -n 20 "$log"; return 1; }
}

atuin_history() {
  has atuin || return 0
  if [[ -e "$HOME/.atuin/data/history.db" ]]; then echo "already has its history"; else atuin import auto >/dev/null 2>&1 || echo "no earlier history to bring in"; fi
}

# --- run ---------------------------------------------------------------------------------
if ((DRY)); then
  echo "System: $OS, packages from $PKG, WSL: $WSL"
  if [[ "$PKG" == pacman ]]; then
    echo "Lists: ${pacman_groups[*]}"
    bash scripts/install-pacman.sh --dry-run "${pacman_groups[@]}"
  fi
  bash stow-all.sh --dry-run
  if [[ "$WSL" == 1 ]]; then echo; echo "On Windows:"; windows_side -DryRun; fi
  exit 0
fi

case "$PKG" in
pacman) step "Packages (${pacman_groups[*]})" bash scripts/install-pacman.sh "${pacman_groups[@]}" ;;
apt) step "Packages" bash scripts/install-apt.sh ;;
brew)
  step "Homebrew" bash scripts/install-brew.sh
  step "Packages" brew bundle --file packages/brew-Brewfile
  ;;
*) echo "No pacman, apt or Homebrew here, so no packages." >&2 ;;
esac
((AUR)) && [[ "$PKG" == pacman ]] && step "AUR apps" aur_apps

step "Settings" link_settings
if has Hyprland; then step "Desktop state" seed_files; fi

[[ "$OS" == linux && "$PKG" == apt ]] && step "Locale" bash scripts/ensure-locale.sh
if [[ "${DOTFILES_INSTALL_FONTS:-1}" == 1 && "$OS" == linux ]]; then
  step "Fonts" bash scripts/install-fonts.sh
fi

step "mise" bash scripts/install-mise.sh
step "Languages and tools" bash scripts/install-mise-globals.sh
[[ "$PKG" == apt ]] && step "Extras for Ubuntu" ubuntu_extras
if [[ "$WSL" == 1 ]]; then
  step "WSL" bash scripts/wsl-post.sh
  step "Windows" windows_side
fi

step "Neovim plugins" neovim_plugins
step "Language servers for Claude Code" bash scripts/install-language-servers.sh
step "Claude Code" claude_code
step "Private settings, cca and the Claude setup" private_settings
step "Shell history" atuin_history

if [[ "$PKG" == pacman && "$WSL" == 0 ]]; then
  has flatpak && [[ -d /run/systemd/system ]] && step "Flatpak apps" flatpak_apps
  step "Services" bash scripts/setup-services.sh
  [[ -d "system/$(uname -n)" ]] && step "Hardware of this machine" bash scripts/setup-hardware.sh
fi
[[ "$OS" == linux ]] && step "Login shell" login_shell

echo
if ((${#failed[@]})); then
  echo "Done, except: ${failed[*]}"
  echo "Read the message above each one, then run ./bootstrap.sh again."
else
  echo "All steps finished."
fi
cat <<'E2'

Left for you, because they need a login or a choice:
  1. Restart, so the login shell, groups and services take effect.
  2. sudo tailscale up
  3. scripts/copy-private.sh <user>@<other machine>     (keys, own projects)
  4. What the step "Private settings" left for you, if anything.
  5. In the first new zellij session, press y when a plugin asks for permission.
E2
((${#failed[@]} == 0))
