#!/usr/bin/env bash
# Sets OS (linux|mac), WSL (0|1) and PKG (pacman|apt|brew|none).
set -euo pipefail

OS="linux"
WSL="0"
PKG="none"

if [[ "$(uname -s)" == "Darwin" ]]; then
  OS="mac"
  PKG="brew"
elif command -v pacman >/dev/null 2>&1; then
  PKG="pacman"
elif command -v apt-get >/dev/null 2>&1; then
  PKG="apt"
fi

if grep -qi microsoft /proc/version 2>/dev/null; then
  WSL="1"
fi

export OS WSL PKG
