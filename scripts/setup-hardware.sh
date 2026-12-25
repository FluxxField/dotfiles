#!/usr/bin/env bash
# Services for this one machine's hardware, from system/<its name>/: programs in bin/ go to
# /usr/local/bin, units in units/ to systemd, and are turned on. Safe to run again.
set -euo pipefail
cd "$(dirname "$0")/.."
dir="system/$(uname -n)"
[[ -d "$dir" && -d /run/systemd/system ]] || { echo "Nothing for this machine."; exit 0; }

changed=0
put() { # <file> <folder> <mode>
  cmp -s "$1" "$2/$(basename "$1")" && return 0
  sudo install -m "$3" "$1" "$2/" && changed=1 && echo "installed $(basename "$1")"
}
shopt -s nullglob
for file in "$dir"/bin/*; do put "$file" /usr/local/bin 755; done
for file in "$dir"/units/*; do put "$file" /etc/systemd/system 644; done
if ((changed)); then sudo systemctl daemon-reload; fi
for file in "$dir"/units/*; do sudo systemctl enable --now "$(basename "$file")" || echo "Could not turn on $(basename "$file")" >&2; done
