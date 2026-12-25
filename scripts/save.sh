#!/usr/bin/env bash
# Save both halves of the dotfiles to GitHub: this public repo and ~/.dotfiles-private.
#
#   scripts/save.sh "what changed"     (or: make save m="what changed")
#
# The public half shows what would go out and asks first, and nothing goes out with a private name in it.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
private="${DOTFILES_PRIVATE_DIR:-$HOME/.dotfiles-private}"

if [[ -x "$private/save.sh" ]]; then
  echo "Private"
  "$private/save.sh" || echo "The private half was not saved, see above." >&2
fi

echo "Public"
if [[ -n "$(git status --porcelain)" ]]; then
  message="${1:-}"
  [[ -n "$message" ]] || { git status --short; echo 'Say what changed: make save m="..."' >&2; exit 2; }
  git status --short
  [[ -t 0 ]] || { echo "Run this in a terminal: it asks before it saves." >&2; exit 2; }
  read -rp "Save all of these to the public repo? [y/N] " answer
  [[ "$answer" == [yY]* ]] || exit 0
  git add -A
  bash scripts/check-public.sh --cached || { git reset -q; exit 1; } # nothing is committed then
  git commit -m "$message"
fi
git pull -q --no-rebase --no-edit
if [[ -n "$(git log --oneline '@{u}..HEAD')" ]]; then
  bash scripts/check-public.sh
  git push
else
  echo "Nothing new to push."
fi
