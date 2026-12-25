# The one command for a new Windows machine, in PowerShell:
#
#   irm https://raw.githubusercontent.com/FluxxField/dotfiles/main/install.ps1 | iex
#
# It gets WSL and Ubuntu, then runs install.sh in there. That sets up the Linux side, and from
# there the Windows side too: programs, fonts and Windows Terminal (scripts/win/setup.ps1).
# Safe to run again. After a restart it goes on where it stopped.
# To only see what it would do:  $env:DOTFILES_DRY_RUN = 1

function Get-LinuxDistro {
  $env:WSL_UTF8 = '1'
  $names = @(wsl.exe --list --quiet)
  if ($LASTEXITCODE -ne 0) { return $null }
  $names = @($names | ForEach-Object { "$_".Trim() } | Where-Object { $_ -and $_ -notlike 'docker-desktop*' })
  $ubuntu = @($names | Where-Object { $_ -like 'Ubuntu*' })
  if ($ubuntu.Count) { return $ubuntu[0] }
  if ($names.Count) { return $names[0] }
  return $null
}

function Install-Dotfiles {
  $ErrorActionPreference = 'Continue'
  $dry = [bool]$env:DOTFILES_DRY_RUN
  $url = 'https://raw.githubusercontent.com/FluxxField/dotfiles/main/install.sh'
  $again = 'Restart Windows, then run the same line again. It goes on from here.'

  if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
    Write-Host 'This Windows has no WSL. It needs Windows 11, or Windows 10 version 2004 or newer.'
    return
  }

  Write-Host '== WSL'
  wsl.exe --status | Out-Null
  if ($LASTEXITCODE -ne 0) {
    if ($dry) { Write-Host 'would install WSL'; return }
    Write-Host 'Installing WSL. Windows asks for permission.'
    try { Start-Process wsl.exe -ArgumentList '--install', '--no-distribution' -Verb RunAs -Wait }
    catch { Write-Host "WSL was not installed: $_"; return }
    wsl.exe --status | Out-Null
    if ($LASTEXITCODE -ne 0) { Write-Host $again; return }
  } else { Write-Host 'already there' }

  Write-Host '== Linux'
  $distro = Get-LinuxDistro
  if (-not $distro) {
    if ($dry) { Write-Host 'would install Ubuntu'; return }
    Write-Host 'Installing Ubuntu. Choose a user name and password when it asks.'
    Write-Host 'If you then get a Linux prompt, type: exit'
    wsl.exe --install -d Ubuntu
    $distro = Get-LinuxDistro
    if (-not $distro) { Write-Host $again; return }
  } else { Write-Host "$distro is already there" }

  wsl.exe -d $distro -e true
  if ($LASTEXITCODE -ne 0) { Write-Host "$distro does not start yet. $again"; return }

  Write-Host "== Everything else, from $distro"
  if ($dry) { Write-Host "would run $url in $distro"; return }
  wsl.exe -d $distro --cd '~' -e bash -lc "curl -fsSL $url | bash"
  if ($LASTEXITCODE -ne 0) { Write-Host 'Something did not finish, see above. You can run the same line again.'; return }
  Write-Host 'Done. Close this window and open Windows Terminal.'
}

Install-Dotfiles
