SHELL := /usr/bin/env bash
.DEFAULT_GOAL := help

HOST := $(shell hostname)

help:
	@echo "Targets: bootstrap | update | windows | link | unlink | restow | adopt | adopt-dry | adopt-merge | ensure-locale | mise-install | mise-install-globals | ohmyzsh-install | nvim-subtree-pull | nvim-subtree-push | nvim-stable | nvim-nightly | nvim-switch-stable | nvim-switch-nightly | fonts-linux | fonts-windows | startup | private | save | check-public | doctor"

bootstrap:
	bash bootstrap.sh

startup:
	bash scripts/startup.sh

link:
	bash stow-all.sh

unlink:
	find stow -maxdepth 1 -mindepth 1 -type d ! -name hosts -printf "%f\n" | xargs -I{} stow -d stow -t $$HOME -D {}

restow: unlink link

adopt:
		bash scripts/adopt-existing.sh

adopt-dry:
	bash scripts/adopt-existing.sh --dry-run

adopt-merge:
	@echo "1) Adopting existing files (will backup to .migration_backups/)..."
	bash scripts/adopt-existing.sh
	@echo "2) Launching merge tool against latest backups..."
	MERGE_TOOL=$${MERGE_TOOL:-nvimdiff} bash scripts/merge-from-backup.sh

ensure-locale:
	bash scripts/ensure-locale.sh

ohmyzsh-install:
	bash scripts/ohmyzsh-install.sh

mise-install:
	bash scripts/install-mise.sh

mise-install-globals:
	bash scripts/install-mise-globals.sh

nvim-subtree-pull:
	bash scripts/nvim-subtree.sh pull

nvim-subtree-push:
	bash scripts/nvim-subtree.sh push

nvim-stable:
	bash scripts/nvim-manager.sh use stable

nvim-nightly:
	bash scripts/nvim-manager.sh use nightly

nvim-current:
	bash scripts/nvim-manager.sh current

fonts-linux:
	bash scripts/install-fonts.sh

fonts-windows:
	/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$$(wslpath -w scripts/win/install-fonts.ps1)"

windows:
	/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$$(wslpath -w scripts/win/setup.ps1)"

update:
	bash install.sh

private:
	bash scripts/private.sh

save:
	@bash scripts/save.sh "$(m)"

check-public:
	@bash scripts/check-public.sh

doctor:
	@bash scripts/doctor.sh
