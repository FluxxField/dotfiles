#!/usr/bin/env bash
# Install lists from packages/pacman/ on CachyOS / Arch.
#   scripts/install-pacman.sh [--dry-run] terminal desktop dev ...
# A name the repositories do not know is reported and skipped, so one renamed package
# cannot stop the whole install. Always a full upgrade: Arch does not support partial ones.
# DOTFILES_YES=1 answers pacman's questions with the default.
set -euo pipefail
cd "$(dirname "$0")/.."

DRY=0
[[ "${1:-}" == --dry-run ]] && { DRY=1; shift; }
flags=()
[[ "${DOTFILES_YES:-0}" == 1 ]] && flags=(--noconfirm)

names() { sed 's/#.*//' "$@" | tr -s ' \t' '\n' | grep -v '^$' | sort -u; }

files=()
for group in "$@"; do files+=("packages/pacman/$group.txt"); done

((DRY)) || sudo pacman -Syu "${flags[@]}"

known="$(pacman -Slq | sort -u)"
mapfile -t install < <(comm -12 <(names "${files[@]}") <(echo "$known"))
mapfile -t unknown < <(comm -23 <(names "${files[@]}") <(echo "$known"))

((${#unknown[@]})) && echo "Not in the repositories, skipped: ${unknown[*]}" >&2
if ((DRY)); then
  mapfile -t missing < <(pacman -T "${install[@]}" || true)
  echo "Would install: ${missing[*]:-nothing, all there}"
  exit 0
fi
sudo pacman -S --needed "${flags[@]}" "${install[@]}"
