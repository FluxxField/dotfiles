#!/usr/bin/env bash
# Get the private half of these dotfiles into ~/.dotfiles-private and put it in place: the Claude Code
# setup, cca, and work settings. Safe to run again. Without access to that repo it does nothing.
#
#   scripts/private.sh             settings that are different stay
#   scripts/private.sh --replace   replace them (backed up)
set -euo pipefail
repo="${DOTFILES_PRIVATE_REPO:-FluxxField/claude-harness}"
dir="${DOTFILES_PRIVATE_DIR:-$HOME/.dotfiles-private}"
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$PATH"

if [[ ! -d "$dir/.git" ]]; then
  if [[ -d "$repo" ]]; then # a local copy, for tests
    git clone -q "$repo" "$dir"
  else
    if ! gh auth status >/dev/null 2>&1; then
      [[ -t 0 ]] || { echo "Log in to GitHub first (gh auth login), then run scripts/private.sh"; exit 1; }
      gh auth login --hostname github.com --git-protocol https --web
    fi
    gh repo view "$repo" --json name >/dev/null 2>&1 || { echo "No access to $repo, skipped."; exit 0; }
    git clone -q -c credential.https://github.com.helper= \
      -c credential.https://github.com.helper='!gh auth git-credential' "https://github.com/$repo.git" "$dir"
  fi
elif [[ -z "$(git -C "$dir" status --porcelain)" ]]; then
  git -C "$dir" pull -q --ff-only || echo "Could not update $dir, going on with what is there." >&2
else
  echo "$dir has unsaved changes, not updated. Save them with: make save" >&2
fi
DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)" bash "$dir/setup.sh" "$@"
