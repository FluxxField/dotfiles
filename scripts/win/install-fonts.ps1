# Install the Nerd Fonts from fonts/manifest.json for this Windows user (no admin needed).
# Copying a font file is not enough: Windows only sees it once it is in the registry.
[CmdletBinding()]
param(
  [switch]$DryRun,
  [string]$LocalAppData = $env:LOCALAPPDATA, # this and the next one: other places, for testing
  [string]$key = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue' # the progress bar makes downloads very slow
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$manifest = Get-Content (Join-Path $root 'fonts\manifest.json') -Raw | ConvertFrom-Json
$fonts = Join-Path $LocalAppData 'Microsoft\Windows\Fonts'
if (-not $DryRun) {
  New-Item -ItemType Directory -Force -Path $fonts | Out-Null
  if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
}

Add-Type -Namespace Dotfiles -Name Fonts -MemberDefinition @'
[DllImport("gdi32.dll", CharSet = CharSet.Unicode)]
public static extern int AddFontResourceW(string path);
[DllImport("user32.dll")]
public static extern IntPtr SendMessageTimeout(IntPtr window, uint message, IntPtr w, IntPtr l, uint flags, uint timeout, out IntPtr result);
'@

# Windows itself often registers a second copy, called <name>_0.ttf. That counts too.
function Get-Registered {
  $all = @{}
  $item = Get-ItemProperty $key -ErrorAction SilentlyContinue
  if ($item) { $item.PSObject.Properties | ForEach-Object { $all[("$($_.Value)" -replace '_\d+(?=\.\w+$)').ToLower()] = $true } }
  $all
}

# Makes Windows see the font files that are in our fonts folder. Returns how many were new.
function Register-Fonts($files) {
  $known = Get-Registered
  $new = 0
  foreach ($file in $files) {
    if ($known[$file.FullName.ToLower()]) { continue }
    $new++
    if ($DryRun) { continue }
    New-ItemProperty -Path $key -Name "$($file.BaseName) (TrueType)" -Value $file.FullName -PropertyType String -Force | Out-Null
    [Dotfiles.Fonts]::AddFontResourceW($file.FullName) | Out-Null
  }
  $new
}

function Get-Installed($family) {
  @(Get-ChildItem -Path $fonts -Filter "$family*NerdFont*" -File -ErrorAction SilentlyContinue |
      Where-Object { $_.Extension -in '.ttf', '.otf' -and $_.BaseName -notmatch '_\d+$' })
}

$changed = 0
$families = @($manifest.nerd_fonts)
if ($manifest.include_symbols) { $families += 'NerdFontsSymbolsOnly' }
foreach ($family in $families) {
  $files = Get-Installed ($family -replace 'NerdFontsSymbolsOnly', 'Symbols')
  if (-not $files.Count) {
    if ($DryRun) { Write-Host "would install $family"; continue }
    Write-Host "Downloading $family"
    $work = Join-Path $env:TEMP ([Guid]::NewGuid())
    New-Item -ItemType Directory -Path $work | Out-Null
    try {
      Invoke-WebRequest -UseBasicParsing -OutFile "$work\font.zip" `
        -Uri "https://github.com/ryanoasis/nerd-fonts/releases/latest/download/$family.zip"
      Expand-Archive "$work\font.zip" "$work\font"
      Get-ChildItem "$work\font" -Recurse -Include *.ttf, *.otf | Copy-Item -Destination $fonts
    } finally { Remove-Item $work -Recurse -ErrorAction SilentlyContinue }
    $files = Get-Installed ($family -replace 'NerdFontsSymbolsOnly', 'Symbols')
  }
  $new = Register-Fonts $files
  $changed += $new
  if ($new) { Write-Host "${family}: $new $(if ($DryRun) { 'files Windows does not know yet' } else { 'files made known to Windows' })" }
  else { Write-Host "${family}: already there" }
}

if ($changed -and -not $DryRun) {
  $result = [IntPtr]::Zero
  [Dotfiles.Fonts]::SendMessageTimeout([IntPtr]0xffff, 0x1D, [IntPtr]::Zero, [IntPtr]::Zero, 2, 1000, [ref]$result) | Out-Null
}
