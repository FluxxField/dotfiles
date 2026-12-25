#!/usr/bin/env bash
# Turn on background services (CachyOS / Arch). Safe to run again.
set -euo pipefail

if [[ ! -d /run/systemd/system ]]; then
  echo "No systemd here, nothing to turn on."
  exit 0
fi
has() { command -v "$1" >/dev/null 2>&1; }
on() { sudo systemctl enable --now "$1" || echo "Could not turn on $1" >&2; }
user_on() { systemctl --user enable --now "$1" || echo "Could not turn on $1" >&2; }

# Firewall first, so ssh is only reachable over Tailscale.
if has ufw; then
  sudo ufw default deny incoming
  sudo ufw allow in on tailscale0 to any port 22 proto tcp
  echo y | sudo ufw enable
  on ufw
  on sshd
fi
has bluetoothctl && on bluetooth
has tailscale && on tailscaled
if has docker; then
  on docker
  [[ " $(id -nG "$(id -un)") " == *" docker "* ]] || sudo usermod -aG docker "$(id -un)"
fi

systemctl --user daemon-reload || true
has syncthing && user_on syncthing
has ydotool && user_on ydotool
[[ -e "$HOME/.config/systemd/user/claude-scratch-sweep.timer" ]] && user_on claude-scratch-sweep.timer
exit 0
