#!/usr/bin/env bash
# Copy what must not be in this public repo from another machine of yours, over ssh:
# keys, the git identity per company, work layouts, and projects that are not on GitHub yet.
#
#   scripts/copy-private.sh <user>@<other machine>            show what would be copied
#   scripts/copy-private.sh <user>@<other machine> --copy     copy it
#
# Files that already exist here are never overwritten.
set -euo pipefail
from="${1:-}"
[[ -n "$from" ]] || { sed -n '2,8s/^# \{0,1\}//p' "$0"; exit 2; }

PATHS=(.ssh/ .gnupg/ .config/git/ github/peer.nvim/ github/smart-motion.nvim/
  .dotfiles/stow/zellij/.config/zellij/layouts/)

dry=(--dry-run)
[[ "${2:-}" == --copy ]] && dry=()
for path in "${PATHS[@]}"; do
  if [[ -d "$HOME/$path.git" ]]; then
    echo "~/$path is already here, skipped"
    continue
  fi
  ((${#dry[@]})) || mkdir -p "$HOME/$path"
  if list="$(rsync -a --ignore-existing --out-format='%n' "${dry[@]}" \
    --exclude authorized_keys --exclude '*.sock' --exclude 'S.*' --exclude '*.lock' --exclude '.#lk*' \
    --exclude /delta.inc --exclude /gpg-agent.conf \
    "$from:$path" "$HOME/$path")"; then
    echo "~/$path: $(grep -cv '/$' <<<"$list" || true) files"
  else
    echo "~/$path: could not be read from $from" >&2
  fi
done
if ((${#dry[@]})); then
  echo "Nothing copied yet. Add --copy to do it."
else
  chmod 700 "$HOME/.ssh" "$HOME/.gnupg"
fi
