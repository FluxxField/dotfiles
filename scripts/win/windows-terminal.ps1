# Put our look and keys into Windows Terminal's own settings, and leave the rest of them alone:
# the list of profiles is different on every machine.
[CmdletBinding()]
param(
  [switch]$DryRun,
  [string]$LocalAppData = $env:LOCALAPPDATA # another folder, for testing
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$ours = Join-Path $root 'win\windows-terminal'
$utf8 = New-Object System.Text.UTF8Encoding $false

function Set-Key($object, $name, $value) {
  if ($object.PSObject.Properties[$name]) { $object.$name = $value }
  else { $object | Add-Member -NotePropertyName $name -NotePropertyValue $value }
}

# Add our entries to a list, in place of the ones with the same id.
function Merge-List($theirs, $new, $id) {
  $ids = @($new | ForEach-Object { $_.$id })
  , @(@($theirs | Where-Object { $_ -and $_.$id -notin $ids }) + @($new))
}

# The colours. Neovim writes this file each time its theme changes, so only fill it in when missing.
$scheme = Join-Path $LocalAppData 'Microsoft\Windows Terminal\Fragments\Neovim\theme.json'
if (-not (Test-Path $scheme)) {
  if ($DryRun) { Write-Host 'would add the Neovim colours' }
  else {
    New-Item -ItemType Directory -Force -Path (Split-Path $scheme) | Out-Null
    Copy-Item (Join-Path $ours 'neovim-colors.json') $scheme
    Write-Host 'added the Neovim colours'
  }
}

$folders = @('Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState', 'Microsoft\Windows Terminal') |
  ForEach-Object { Join-Path $LocalAppData $_ }
$file = $folders | ForEach-Object { Join-Path $_ 'settings.json' } | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $file) { $file = Join-Path $folders[0] 'settings.json' }

$before = ''
$settings = [pscustomobject]@{}
if (Test-Path $file) {
  $before = [IO.File]::ReadAllText($file)
  try { if ($before.Trim()) { $settings = $before | ConvertFrom-Json } }
  catch { throw "Could not read $file (comments in it?), so it was left alone." }
}
$start = $settings | ConvertTo-Json -Depth 32

$shared = [IO.File]::ReadAllText((Join-Path $ours 'shared.json')) | ConvertFrom-Json
$lists = @{ actions = 'id'; keybindings = 'keys'; themes = 'name' }
foreach ($entry in $shared.PSObject.Properties) {
  if ($entry.Name -eq 'profiles') { continue }
  $value = $entry.Value
  if ($lists[$entry.Name]) { $value = Merge-List $settings.($entry.Name) $entry.Value $lists[$entry.Name] }
  Set-Key $settings $entry.Name $value
}
if (-not $settings.profiles) { Set-Key $settings 'profiles' ([pscustomobject]@{ list = @() }) }
Set-Key $settings.profiles 'defaults' $shared.profiles.defaults

# Open Linux by default, unless you chose something else than the Windows shells yourself.
$windowsShells = '{61c54bbd-c2c6-5271-96e7-009a87ff44bf}', '{0caa0dad-35be-5f56-a8ff-afceeeaa6101}', '', $null
$linux = @($settings.profiles.list | Where-Object { $_.source -match 'Wsl|WSL|Ubuntu' -and -not $_.hidden }) | Select-Object -First 1
if ($linux -and $settings.defaultProfile -in $windowsShells) { Set-Key $settings 'defaultProfile' $linux.guid }

$after = $settings | ConvertTo-Json -Depth 32
if ($after -ceq $start) { Write-Host 'settings: already the same'; return }
if ($DryRun) { Write-Host "would update $file"; return }
New-Item -ItemType Directory -Force -Path (Split-Path $file) | Out-Null
if ($before) { Copy-Item $file "$file.before-$(Get-Date -Format yyyyMMdd-HHmmss)" }
[IO.File]::WriteAllText($file, $after, $utf8)
Write-Host "updated $file"
