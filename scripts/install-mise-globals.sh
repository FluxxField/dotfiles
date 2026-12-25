#!/usr/bin/env bash
# Install what ~/.config/mise lists (stow/mise, and stow/mise-tools on Ubuntu).
# To add something, add it to those files.
set -euo pipefail
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$HOME/.cargo/bin:$PATH"
command -v mise >/dev/null || { echo "mise is not installed (scripts/install-mise.sh)" >&2; exit 1; }
cd "$HOME"
# Languages first: the npm tools need node, and the cargo tools need rust.
mise install -y rust node go
mise install -y
mise reshim
