# The Windows side: programs, fonts, Windows Terminal. bootstrap.sh runs this from WSL.
# By hand:  powershell -ExecutionPolicy Bypass -File setup.ps1 [-DryRun]
[CmdletBinding()]
param([switch]$DryRun)

$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$failed = @()

Write-Host '-- Programs'
if (Get-Command winget.exe -ErrorAction SilentlyContinue) {
  $ids = Get-Content (Join-Path $root 'packages\winget.txt') |
    ForEach-Object { ($_ -replace '#.*').Trim() } | Where-Object { $_ }
  foreach ($id in $ids) {
    # Not an exact match: programs installed without winget show up as e.g. Google.Chrome.EXE.
    winget.exe list --id $id --accept-source-agreements --disable-interactivity | Out-Null
    if ($LASTEXITCODE -eq 0) { continue }
    if ($DryRun) { Write-Host "would install $id"; continue }
    Write-Host "Installing $id"
    winget.exe install --id $id --exact --source winget --silent `
      --accept-package-agreements --accept-source-agreements --disable-interactivity
    if ($LASTEXITCODE -ne 0) { $failed += $id }
  }
} else {
  Write-Host 'No winget here. Install "App Installer" from the Microsoft Store, then run this again.'
  $failed += 'programs'
}

Write-Host '-- Fonts'
try { & (Join-Path $PSScriptRoot 'install-fonts.ps1') -DryRun:$DryRun } catch { Write-Host $_; $failed += 'fonts' }

Write-Host '-- Windows Terminal'
try { & (Join-Path $PSScriptRoot 'windows-terminal.ps1') -DryRun:$DryRun } catch { Write-Host $_; $failed += 'Windows Terminal' }

if ($failed.Count) { Write-Host "Not finished: $($failed -join ', ')"; exit 1 }
exit 0
