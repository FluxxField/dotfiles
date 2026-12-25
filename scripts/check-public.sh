#!/usr/bin/env bash
# This repo is public. Stop when a key or a private name is about to go out.
# Looks at the committed files, and at every commit GitHub does not have yet.
#   scripts/check-public.sh --cached   the same, for what is about to be committed
# The private names are in ~/.dotfiles-private/private-names.txt: that list is private itself.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

names="${DOTFILES_PRIVATE_DIR:-$HOME/.dotfiles-private}/private-names.txt"
keys='sk-[A-Za-z0-9_-]{20,}|gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{20,}|AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY|xox[abp]-[0-9]|[sr]k_live_[A-Za-z0-9]|whsec_[A-Za-z0-9]{20,}|postgres(ql)?://[^ :/$]+:[^ @$<{]+@'
if [[ ! -s "$names" ]]; then
  echo "Not checked: $names is missing. Get it with scripts/private.sh" >&2
  exit 1
fi
patterns="$(mktemp)"
trap 'rm "$patterns"' EXIT
{ grep -vE '^(#|[[:space:]]*$)' "$names"; echo "$keys"; } >"$patterns"

where=HEAD
[[ "${1:-}" == --cached ]] && where=--cached
found="$(git grep -niIE -f "$patterns" "$where" -- | cut -c1-200 || true)"
# Also what an earlier commit added and a later one removed: that stays readable in the history.
found+="$(git log HEAD --not --remotes=origin -p --format='%n@@ %h %s' | grep -E '^(\+|@@ [0-9a-f]+ )' |
  grep -iE -f "$patterns" | sed 's/^/in a commit: /' | cut -c1-200 || true)"

if [[ -n "$found" ]]; then
  echo "Stopped. This repo is public and these lines look private:" >&2
  echo "$found" >&2
  echo "Move them to ~/.dotfiles-private. If one is in a commit, that commit has to be redone too." >&2
  exit 1
fi
echo "No private names or keys found."
