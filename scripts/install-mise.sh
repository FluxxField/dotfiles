#!/usr/bin/env bash
# Install mise. Our own .zshrc and config.fish turn it on, so this does not edit them.
set -euo pipefail
export PATH="$HOME/.local/bin:$PATH"
if command -v mise >/dev/null; then
  echo "mise is already installed"
  exit 0
fi
curl -fsSL https://mise.run | sh
