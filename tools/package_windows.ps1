[CmdletBinding()]
param(
  [switch]$SkipBuild
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$RepoRoot = Split-Path -Parent $PSScriptRoot
$App = Join-Path $RepoRoot 'apps\studio'
$Dist = Join-Path $RepoRoot 'dist'
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$Out = Join-Path $RepoRoot ("build-logs\package-" + $Stamp)
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$Results = New-Object System.Collections.ArrayList

function Add-Result([string]$Name, [string]$Status, [string]$Detail) {
  [void]$script:Results.Add([ordered]@{ name = $Name; status = $Status; detail = $Detail })
  $color = 'Gray'
  if ($Status -eq 'PASS') { $color = 'Green' } elseif ($Status -eq 'WARN') { $color = 'Yellow' } elseif ($Status -eq 'FAIL') { $color = 'Red' }
  Write-Host ("[{0}] {1}: {2}" -f $Status, $Name, $Detail) -ForegroundColor $color
}

function Save-And-Exit {
  $failed = @($script:Results | Where-Object { $_.status -eq 'FAIL' })
  $summary = [ordered]@{ timestamp = (Get-Date).ToString('o'); results = $script:Results; failures = $failed.Count }
  $summary | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $Out 'summary.json') -Encoding UTF8
  Write-Host ("Summary: {0}" -f (Join-Path $Out 'summary.json'))
  if ($failed.Count -gt 0) { Write-Host ("Packaging NOT passed: {0} failing check(s)" -f $failed.Count) -ForegroundColor Red; exit 1 }
  Write-Host ("Packaging done: {0}" -f $Dist) -ForegroundColor Green
  exit 0
}

$pubspec = Get-Content -Raw -Encoding UTF8 (Join-Path $App 'pubspec.yaml')
$m = [regex]::Match($pubspec, '(?m)^version:\s*(\d+\.\d+\.\d+)\+(\d+)')
if (-not $m.Success) { Add-Result 'version' 'FAIL' 'pubspec.yaml has no version x.y.z+n'; Save-And-Exit }
$Version = $m.Groups[1].Value
$dartVersion = Get-Content -Raw -Encoding UTF8 (Join-Path $App 'lib\src\version.dart')
$dm = [regex]::Match($dartVersion, "appVersion = '(\d+\.\d+\.\d+)'")
if (-not $dm.Success -or $dm.Groups[1].Value -ne $Version) {
  Add-Result 'version' 'FAIL' ("pubspec {0} and lib/src/version.dart {1} differ" -f $Version, $dm.Groups[1].Value)
  Save-And-Exit
}
Add-Result 'version' 'PASS' ("{0} build {1}" -f $Version, $m.Groups[2].Value)

if (-not $SkipBuild) {
  Push-Location $App
  & flutter build windows --release 2>&1 | ForEach-Object { "$_" } | Tee-Object -FilePath (Join-Path $Out 'build.log') | Out-Host
  $code = $LASTEXITCODE
  Pop-Location
  if ($code -ne 0) { Add-Result 'build_windows' 'FAIL' "flutter build exit $code, see build.log"; Save-And-Exit }
  Add-Result 'build_windows' 'PASS' 'release build'
}

$Release = Join-Path $App 'build\windows\x64\runner\Release'
$required = @('inkbeat_studio.exe', 'flutter_windows.dll', 'inkbeat_media.dll', 'data\app.so', 'data\icudtl.dat', 'data\flutter_assets')
$missing = @($required | Where-Object { -not (Test-Path (Join-Path $Release $_)) })
if ($missing.Count -gt 0) { Add-Result 'release_files' 'FAIL' ("missing: " + ($missing -join ', ')); Save-And-Exit }
Add-Result 'release_files' 'PASS' $Release

$Stage = Join-Path $Dist 'stage\InkBeat Promo Studio'
if (Test-Path (Join-Path $Dist 'stage')) { Remove-Item -Recurse -Force (Join-Path $Dist 'stage') }
New-Item -ItemType Directory -Force -Path $Stage | Out-Null
Copy-Item -Path (Join-Path $Release '*') -Destination $Stage -Recurse -Force

$crtNames = @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')
$crtDir = $null
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (Test-Path $vswhere) {
  $vs = (& $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath | Select-Object -First 1)
  if ($vs) {
    $crtDir = Get-ChildItem -Path (Join-Path $vs 'VC\Redist\MSVC') -Directory -ErrorAction SilentlyContinue |
      Sort-Object Name -Descending |
      ForEach-Object { Get-ChildItem -Path (Join-Path $_.FullName 'x64') -Directory -Filter 'Microsoft.VC14*.CRT' -ErrorAction SilentlyContinue } |
      Where-Object { Test-Path (Join-Path $_.FullName 'vcruntime140_1.dll') } |
      Select-Object -First 1
  }
}
if ($crtDir) {
  foreach ($n in $crtNames) { Copy-Item -Path (Join-Path $crtDir.FullName $n) -Destination $Stage -Force }
  Add-Result 'vc_runtime' 'PASS' ("app-local CRT from " + $crtDir.FullName)
} else {
  Add-Result 'vc_runtime' 'FAIL' 'Visual C++ redistributable files not found (VC\Redist\MSVC\*\x64\Microsoft.VC14*.CRT)'
  Save-And-Exit
}

$Portable = Join-Path $Dist 'stage-portable\InkBeat Promo Studio'
if (Test-Path (Join-Path $Dist 'stage-portable')) { Remove-Item -Recurse -Force (Join-Path $Dist 'stage-portable') }
New-Item -ItemType Directory -Force -Path $Portable | Out-Null
Copy-Item -Path (Join-Path $Stage '*') -Destination $Portable -Recurse -Force
$marker = @(
  'InkBeat Promo Studio - portable version.',
  'Projects and settings are stored in the userdata folder next to this file.',
  'To update: extract the new archive over this folder and keep userdata.',
  '',
  'Portativna versiia InkBeat Promo Studio.',
  'Proiekty i nalashtuvannia zberigaiutsia v papci userdata poruch iz tsym failom.'
)
$utf8 = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllLines((Join-Path $Portable 'portable.txt'), $marker, $utf8)
$ZipName = "InkBeat-Promo-Studio-Portable-$Version.zip"
$ZipPath = Join-Path $Dist $ZipName
if (Test-Path $ZipPath) { Remove-Item -Force $ZipPath }
Compress-Archive -Path (Join-Path $Dist 'stage-portable\InkBeat Promo Studio') -DestinationPath $ZipPath -CompressionLevel Optimal
if (Test-Path $ZipPath) { Add-Result 'portable_zip' 'PASS' ("{0} ({1:N1} MB)" -f $ZipName, ((Get-Item $ZipPath).Length / 1MB)) }
else { Add-Result 'portable_zip' 'FAIL' 'archive was not created' }

$iscc = $null
$cmd = Get-Command ISCC.exe -ErrorAction SilentlyContinue
if ($cmd) { $iscc = $cmd.Source }
foreach ($c in @((Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'), (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe'), (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'))) {
  if (-not $iscc -and (Test-Path $c)) { $iscc = $c }
}
$SetupName = "InkBeat-Promo-Studio-Setup-$Version.exe"
if (-not $iscc) {
  Add-Result 'installer' 'WARN' 'Inno Setup 6 not found: install it from https://jrsoftware.org/isdl.php (free) to build Setup.exe; the portable archive is ready'
} else {
  $iss = Join-Path $RepoRoot 'installer\InkBeat.iss'
  $icon = Join-Path $App 'windows\runner\resources\app_icon.ico'
  & $iscc "/DAppVersion=$Version" "/DSourceDir=$Stage" "/DOutputDir=$Dist" "/DIconFile=$icon" $iss 2>&1 | ForEach-Object { "$_" } | Tee-Object -FilePath (Join-Path $Out 'iscc.log') | Out-Null
  $setup = Join-Path $Dist $SetupName
  if ($LASTEXITCODE -eq 0 -and (Test-Path $setup)) { Add-Result 'installer' 'PASS' ("{0} ({1:N1} MB)" -f $SetupName, ((Get-Item $setup).Length / 1MB)) }
  else { Add-Result 'installer' 'FAIL' 'ISCC failed, see iscc.log' }
}

$lines = @()
foreach ($name in @($SetupName, $ZipName)) {
  $p = Join-Path $Dist $name
  if (Test-Path $p) { $lines += ("{0}  {1}" -f (Get-FileHash -Algorithm SHA256 $p).Hash.ToLowerInvariant(), $name) }
}
[IO.File]::WriteAllLines((Join-Path $Dist 'SHA256SUMS.txt'), [string[]]$lines, $utf8)
Add-Result 'checksums' 'PASS' ("SHA256SUMS.txt: {0} file(s)" -f $lines.Count)
Save-And-Exit
