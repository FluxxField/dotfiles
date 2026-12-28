# Dotfiles

Everything that makes a machine mine, set up by one command that finds out by itself where it is running.

## New machine

**CachyOS** (choose the Hyprland + Noctalia desktop and the Workman keyboard in its installer), **Ubuntu** or **WSL**,
in a terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/FluxxField/dotfiles/main/install.sh | bash
```

**Windows**, in PowerShell:

```powershell
irm https://raw.githubusercontent.com/FluxxField/dotfiles/main/install.ps1 | iex
```

| It finds | It sets up |
|---|---|
| CachyOS / Arch | pacman packages, Hyprland, Noctalia, kitty, services, flatpaks; laptop extras when there is a battery |
| Ubuntu | apt packages, and newer tools through mise |
| WSL | the same as Ubuntu or Arch, and the Windows around it: programs, fonts, Windows Terminal |
| Windows | WSL with Ubuntu, then everything in the line above. It may ask for one restart: run the same line again |

The same everywhere: fish, Neovim, zellij, git, the command-line tools, fonts, colours, and the Go and Node versions.

It puts this repo in `~/.dotfiles`, asks for your password for the packages, and asks before it replaces settings that
are already there (the old ones go to `~/.dotfiles-backup/`). A step that fails is listed at the end and the others still
run. Run it again at any time, also to bring a machine up to date: `~/.dotfiles/install.sh` gets the latest version first.

Options go after `bash -s --`, for example `| bash -s -- --games`, or straight after `./bootstrap.sh`.

| Option | What it does |
|---|---|
| `--games` | also Steam and the game tools |
| `--aur` | also the apps in `packages/pacman/aur.txt` |
| `--replace` | replace existing settings without asking (still backed up) |
| `--yes` | no questions; settings that are different stay as they are |
| `--dry-run` | only show what would be installed and linked |

**Then, by hand**, because these need a login or a choice:

1. Restart. In WSL: `wsl --shutdown` in PowerShell, then open Windows Terminal.
2. Connect Tailscale (`tailscale up`, as root).
3. `scripts/copy-private.sh <user>@<other machine>`, then again with `--copy`: keys and projects that are on no GitHub
   come straight from the other machine.
4. What the step "Private settings" left for you: usually closing Claude Code and running `scripts/private.sh` once more,
   and `cca login` per account.
5. In the first new zellij session, press `y` when a plugin asks for permission.

`make doctor` shows what is still missing.

**Not covered:** Syncthing's folders, Claude Code conversations (Syncthing moves those), and the disk and boot setup. `DOTFILES_SHELL=zsh ./bootstrap.sh` keeps zsh as the login shell.

## Two halves

| Half | Where | What |
|---|---|---|
| public | this repo, `~/.dotfiles` | everything that can be public |
| private | `~/.dotfiles-private`, its own private repo | the Claude Code setup, cca's accounts, git identities, work layouts, scripts and services |

`bootstrap.sh` gets the private half with `scripts/private.sh`, after asking you to log in to GitHub. Without access to it,
that step is skipped and the rest works. Logins, keys and conversations are in neither half.

**Keeping it up to date**

* Settings are links, so an edit is already in one of the halves. It only has to be saved.
* `make save m="what changed"` saves both. It shows the public changes and asks first.
* The private half also saves itself once a day, on the desktop.
* Every push of this repo is checked for keys and private names (`.githooks/pre-push`, `scripts/check-public.sh`).
* `make doctor` lists what is not saved yet, and settings that are in neither half. App data it should ignore goes in
  `packages/not-managed.txt`.

## Adding something

| To add | Do this |
|---|---|
| a program on CachyOS | a line in one of the lists in `packages/pacman/` |
| a program on Ubuntu | `packages/apt.txt`, or `stow/mise-tools/.config/mise/conf.d/cli-tools.toml` when apt's is old |
| a program on Windows | `packages/winget.txt` |
| a language or npm tool | `stow/mise/.config/mise/config.toml` |
| a version for one project | `mise.toml` in that project, with an exact number. Other folders keep the versions above |
| a settings file | `stow/<name>/` with the same path as in your home folder, then `./stow-all.sh` |
| settings or scripts for one machine | `stow/hosts/<its name>/` |
| services for one machine's hardware | `system/<its name>/` (`bin/` and `units/`) |
| private settings | `~/.dotfiles-private/stow/<name>/`, then `scripts/private.sh` |

Nothing private goes in here: no keys, client names or server addresses. They go in the private half, keys in neither.

## What it sets up

| Package in `stow/` | Linked on | What |
|---|---|---|
| `hypr`, `noctalia` | Hyprland | window manager, key bindings, bar, the `hypr-*` helper scripts |
| `kitty`, `fish` | where installed | terminal and shell |
| `claude-tools` | CachyOS | daily clean-up of old Claude Code scratch folders, which are in memory there |
| `claude-lsp` | everywhere | starts the TypeScript server for Claude Code so that it finds every reference |
| `nvim`, `zellij`, `lazygit`, `yazi`, `atuin`, `git` (with delta) | everywhere | editor and terminal tools |
| `mise` | everywhere | go, node, rust, npm tools |
| `mise-tools`, `zsh` | not on CachyOS | newer command-line tools for Ubuntu, and zsh settings |
| `zshenv`, `env`, `bin`, `gnupg` | everywhere | what every zsh reads, shared settings, small scripts, signing |
| `games` | where Steam is | MangoHud, frame generation, game workspace router, key remapping, mod tools |
| `flatpak` | where installed | app permissions |

`stow-all.sh` links **file by file**, so a program's own data (keys, history) never lands in this repo. Only the nvim,
zellij and yazi folders are linked whole. `seed/` holds files that are copied, because the program rewrites them.
All machines share one `monitors.lua`: a rule only counts when its screen is there.

## Colours

Everything follows the Neovim theme. When it changes, `nvim/lua/terminal_look.lua` writes:

| For | File |
|---|---|
| kitty (and zellij, atuin, yazi, lazygit through it) | `~/.local/state/nvim/kitty-colors.conf` |
| delta, the backgrounds of changed lines | `~/.local/state/nvim/delta.gitconfig` |
| Claude Code, theme "Neovim" (`"theme": "custom:neovim"`) | `~/.claude-accounts/<account>/themes/neovim.json` |
| Windows Terminal, scheme "Neovim" | `%LOCALAPPDATA%\Microsoft\Windows Terminal\Fragments\Neovim\theme.json` |

Tool settings only use the terminal's 16 colours, never fixed ones.

## Repo layout

```
install.sh            the one command: gets this repo and runs bootstrap.sh
install.ps1           the same for Windows: gets WSL and Ubuntu, then runs install.sh in there
bootstrap.sh          everything, in order
stow-all.sh           links the settings (--dry-run, --ask, --replace)
packages/pacman/      CachyOS lists: terminal, desktop, dev, laptop, laptop-asus, games, aur
packages/             apt.txt, winget.txt, flatpak.txt, brew-Brewfile
stow/                 the settings, one folder per program
seed/                 files that are copied instead of linked
fonts/manifest.json   Nerd Fonts for Linux and Windows
scripts/              one script per step
system/<machine>/     programs and services for one machine's hardware
win/, scripts/win/    Windows: programs, fonts, Windows Terminal
zellij-altkeys/       source of the zellij plugin in stow/zellij/.config/zellij/plugins
```

| Script | What |
|---|---|
| `scripts/install-pacman.sh [--dry-run] <lists>` | full upgrade, then the lists; unknown names are reported and skipped |
| `scripts/install-apt.sh` | `packages/apt.txt`, and `bat` / `fd` under their normal names |
| `scripts/install-mise.sh`, `install-mise-globals.sh` | mise, and what its files list |
| `scripts/install-language-servers.sh` | the TypeScript, Go and Rust servers Claude Code looks code up with |
| `scripts/install-fonts.sh`, `win/install-fonts.ps1` | the fonts in `fonts/manifest.json` |
| `scripts/setup-hardware.sh` | what `system/<this machine>/` holds: fan speeds and graphics card power on the desktop |
| `scripts/setup-services.sh` | firewall (ssh only over Tailscale), Docker, Bluetooth, Tailscale, Syncthing |
| `scripts/private.sh` | the private half: gets it, links it, sets up cca, Claude Code and its plugins |
| `scripts/save.sh "what changed"` | saves both halves to GitHub |
| `scripts/check-public.sh` | stops a push with a key or a private name in it |
| `scripts/copy-private.sh` | keys and projects from another machine; never overwrites |
| `scripts/doctor.sh` | what is missing on this machine |
| `scripts/nvim-manager.sh use stable` (or `nightly`) | Neovim from GitHub, for Ubuntu |
| `nvim -l tests/live_rename.lua` | test renaming while you type (`lua/live_rename.lua`) and the refactoring keys (`lua/refactor.lua`) with the real language servers |
| `nvim -l tests/worktrees.lua` | test the worktree list (`lua/worktrees.lua`, `lua/worktree_list.lua`), the project question (`lua/project.lua`) and the commit message check (`lua/commit_message.lua`) on throwaway repositories |
| `scripts/nvim-subtree.sh` | keep the Neovim config in its own repo as well |
| `scripts/adopt-existing.sh`, `merge-from-backup.sh` | take a machine's files into this repo |
| `scripts/startup.sh` | update counts and fastfetch when zsh starts (`DOTFILES_STARTUP_*` in `env.sh`) |
| `scripts/win/setup.ps1 [-DryRun]` | the Windows side; bootstrap runs it from WSL |

`make` lists shortcuts for most of these.

## Windows Terminal

`win/windows-terminal/shared.json` holds our look and keys. `scripts/win/windows-terminal.ps1` puts those into the settings
that are there and leaves the rest alone, because the list of profiles differs per machine. The colours come from
`neovim-colors.json` until Neovim has run once, and from the Neovim theme after that.

## Troubleshooting

* **A step failed in bootstrap**: read the message above it, then run `./bootstrap.sh` again.
* **`mise`, `node` or `go` not found**: open a new terminal.
* **Wrong `nvim` on Ubuntu**: `~/.local/bin` must come early in `PATH` (set in `.zshrc`).
* **Skip the fonts**: `DOTFILES_INSTALL_FONTS=0 ./bootstrap.sh`.
