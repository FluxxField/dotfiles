#!/usr/bin/env bash
# The servers behind Claude Code's code lookup (find references, go to definition). Its plugins only
# start them. Neovim gets its own through Mason. Safe to run again: skips what is already there.
set -euo pipefail
export PATH="$HOME/.local/bin:$HOME/.local/share/mise/shims:$HOME/.cargo/bin:$PATH"
GOPLS=v0.25.0 TS_SERVER=6.1.0 TYPESCRIPT=5.9.2

failed=0
has() { command -v "$1" >/dev/null 2>&1; }
fail() { echo "  $*" >&2; failed=1; }
version() { jq -r .version "$1/package.json" 2>/dev/null || true; }
cd "$HOME"

# In its own folder, so npm never overwrites our launcher (stow/claude-lsp).
server="$HOME/.local/lib/claude-ts-lsp/server"
if [[ "$(version "$server/node_modules/typescript-language-server")" == "$TS_SERVER" &&
  "$(version "$server/node_modules/typescript")" == "$TYPESCRIPT" ]]; then
  echo "TypeScript: already there"
elif has npm; then
  mkdir -p "$server"
  npm install --prefix "$server" --no-audit --no-fund --loglevel=error \
    "typescript-language-server@$TS_SERVER" "typescript@$TYPESCRIPT" >/dev/null && echo "TypeScript: installed" ||
    fail "TypeScript: the npm install failed"
else
  fail "TypeScript: npm is missing (scripts/install-mise-globals.sh)"
fi

if [[ "$("$HOME/.local/bin/gopls" version 2>/dev/null || true)" == *"$GOPLS"* ]]; then
  echo "Go: already there"
elif has go; then
  GOBIN="$HOME/.local/bin" go install "golang.org/x/tools/gopls@$GOPLS" && echo "Go: installed" ||
    fail "Go: go install failed"
else
  fail "Go: go is missing (scripts/install-mise-globals.sh)"
fi

# rustup always has a rust-analyzer command; it only works with the component.
# rust-src is the standard library's source: without it Neovim and Claude Code know no types from it.
if has rustup; then
  rustup component add rust-analyzer rust-src >/dev/null 2>&1 && echo "Rust: in place" || fail "Rust: rustup component add rust-analyzer rust-src failed"
elif rust-analyzer --version >/dev/null 2>&1; then
  echo "Rust: already there"
else
  fail "Rust: rustup is missing (scripts/install-mise-globals.sh)"
fi
exit "$failed"
