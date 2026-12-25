#!/usr/bin/env bash
# Install packages/apt.txt. A name this Ubuntu does not have is reported and skipped.
set -euo pipefail
cd "$(dirname "$0")/.."

command -v apt-get >/dev/null || exit 0

sudo apt-get update
install=() unknown=()
while read -r name; do
  if [[ -n "$(apt-cache madison "$name" 2>/dev/null)" ]]; then install+=("$name"); else unknown+=("$name"); fi
done < <(sed 's/#.*//' packages/apt.txt | tr -s ' \t' '\n' | grep -v '^$' | sort -u)

((${#unknown[@]})) && echo "Not in apt, skipped: ${unknown[*]}" >&2
sudo apt-get install -y "${install[@]}"

# Ubuntu calls these two something else.
if command -v batcat >/dev/null && ! command -v bat >/dev/null; then
  sudo update-alternatives --install /usr/bin/bat bat /usr/bin/batcat 10
fi
if command -v fdfind >/dev/null && ! command -v fd >/dev/null; then
  sudo ln -sf "$(command -v fdfind)" /usr/local/bin/fd
fi
