# delta: git diffs with real code colours. Included from .gitconfig.
# On a machine without delta, git keeps using less.

[core]
	pager = "if command -v delta >/dev/null; then delta; else less; fi"
[interactive]
	diffFilter = "if command -v delta >/dev/null; then delta --color-only; else cat; fi"

[delta]
	# n and N jump to the next and previous file.
	navigate = true
	line-numbers = true
	# The terminal's own 16 colours, so code follows the Neovim theme.
	syntax-theme = ansi
	true-color = always

	file-style = bold blue
	file-decoration-style = none
	hunk-header-style = file line-number syntax
	hunk-header-file-style = bright-black
	hunk-header-line-number-style = bright-black
	hunk-header-decoration-style = none
	line-numbers-left-format = "{nm:>4} "
	line-numbers-right-format = "{np:>4} │ "
	line-numbers-left-style = bright-black
	line-numbers-right-style = bright-black
	line-numbers-zero-style = bright-black
	line-numbers-minus-style = red
	line-numbers-plus-style = green
	whitespace-error-style = reverse red

	# Used until Neovim has written its own backgrounds, below.
	minus-style = red
	minus-emph-style = bold red
	plus-style = green
	plus-emph-style = bold green

# Backgrounds of changed lines, mixed from the Neovim theme (nvim/lua/terminal_look.lua).
[include]
	path = ~/.local/state/nvim/delta.gitconfig
