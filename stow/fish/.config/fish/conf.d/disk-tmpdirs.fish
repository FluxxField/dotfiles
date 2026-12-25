# Keep Claude Code scratchpads on disk, not in the RAM-backed /tmp tmpfs.
# Multi-GB downloads into a scratchpad filled RAM+zram and got the desktop
# session killed by systemd-oomd (2026-10-19, 2026-10-20). Go's GOTMPDIR is
# set separately with `go env -w`, so it applies no matter which shell runs go.
set -gx CLAUDE_CODE_TMPDIR $HOME/.cache/claude-tmp
