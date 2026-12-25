# Read by every zsh, also the ones programs start (Claude Code runs its commands in one).

# mise's shims, so go and node work without an interactive shell. They pick the version of
# the project you are in, the same as `mise activate` does in fish and in .zshrc.
if [ -d "$HOME/.local/share/mise/shims" ]; then
  case ":$PATH:" in
    *":$HOME/.local/share/mise/shims:"*) ;;
    *) PATH="$HOME/.local/share/mise/shims:$PATH" ;;
  esac
  export PATH
fi
[ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"

# Claude Code's scratch files go on disk: /tmp is memory on CachyOS.
export CLAUDE_CODE_TMPDIR="$HOME/.cache/claude-tmp"

# Settings for this machine only, not in the repo.
[ -f "$HOME/.zshenv.local" ] && . "$HOME/.zshenv.local"
true
