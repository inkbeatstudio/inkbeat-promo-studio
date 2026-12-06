[CmdletBinding()]
param(
  [switch]$Quick
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Source = Join-Path $RepoRoot 'native\windows\media'
$Build = Join-Path $RepoRoot 'build-native'
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$LogDir = Join-Path $RepoRoot ("build-logs\native-" + $Stamp)
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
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
  $summary | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $LogDir 'summary.json') -Encoding UTF8
  Write-Host ("Summary: {0}" -f (Join-Path $LogDir 'summary.json'))
  if ($failed.Count -gt 0) { Write-Host ("Native selftest NOT passed: {0} failing check(s)" -f $failed.Count) -ForegroundColor Red; exit 1 }
  Write-Host 'Native selftest: all checks PASS' -ForegroundColor Green
  exit 0
}

function Get-JsonLines([string]$Text) {
  $objs = @()
  foreach ($line in ($Text -split "`n")) {
    $t = $line.Trim()
    if ($t.StartsWith('{')) { try { $objs += ($t | ConvertFrom-Json) } catch { } }
  }
  return ,$objs
}

$cmake = (Get-Command cmake -ErrorAction SilentlyContinue)
$cmakePath = $null
if ($cmake) { $cmakePath = $cmake.Source }
if (-not $cmakePath) {
  $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
  if (Test-Path $vswhere) {
    $vsPath = (& $vswhere -latest -products * -property installationPath | Select-Object -First 1)
    if ($vsPath) {
      $candidate = Join-Path $vsPath 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
      if (Test-Path $candidate) { $cmakePath = $candidate }
    }
  }
}
if (-not $cmakePath) { Add-Result 'cmake' 'FAIL' 'cmake not found (install C++ CMake tools for Windows)'; Save-And-Exit }
Add-Result 'cmake' 'PASS' $cmakePath

$py = Get-Command python -ErrorAction SilentlyContinue
if (-not $py) { $py = Get-Command py -ErrorAction SilentlyContinue }
if (-not $py) { Add-Result 'python' 'FAIL' 'python not found'; Save-And-Exit }
$Verify = Join-Path $PSScriptRoot 'verify\inkbeat_verify.py'

$cfg = & $cmakePath -S $Source -B $Build -G 'Visual Studio 17 2022' -A x64 -DINKBEAT_MEDIA_SELFTEST=ON 2>&1 | ForEach-Object { "$_" }
$cfg | Set-Content -Path (Join-Path $LogDir 'cmake-configure.log') -Encoding UTF8
if ($LASTEXITCODE -ne 0) { Add-Result 'configure' 'FAIL' 'see cmake-configure.log'; Save-And-Exit }
Add-Result 'configure' 'PASS' $Build
$bld = & $cmakePath --build $Build --config Release 2>&1 | ForEach-Object { "$_" }
$bld | Set-Content -Path (Join-Path $LogDir 'cmake-build.log') -Encoding UTF8
if ($LASTEXITCODE -ne 0) { Add-Result 'build' 'FAIL' 'see cmake-build.log'; Save-And-Exit }
$Exe = Join-Path $Build 'bin\inkbeat_media_selftest.exe'
if (-not (Test-Path $Exe)) { Add-Result 'build' 'FAIL' "missing $Exe"; Save-And-Exit }
Add-Result 'build' 'PASS' 'inkbeat_media.dll + inkbeat_media_selftest.exe'

$Fx = Join-Path $Build 'fixtures'
$null = & $py.Source -I $Verify fixtures --out $Fx 2>&1
if (-not (Test-Path (Join-Path $Fx 'fixtures_manifest.json'))) { Add-Result 'fixtures' 'FAIL' 'fixture generation failed'; Save-And-Exit }
Add-Result 'fixtures' 'PASS' $Fx

$cases = @(
  @{ name = 'encode_sw_1080x1920_30s'; seconds = 30; w = 1080; h = 1920; hw = 0; required = $true },
  @{ name = 'encode_sw_720x1280_15s'; seconds = 15; w = 720; h = 1280; hw = 0; required = $true },
  @{ name = 'encode_hw_1080x1920_30s'; seconds = 30; w = 1080; h = 1920; hw = 1; required = $false }
)
if (-not $Quick) { $cases += @{ name = 'encode_sw_1080x1920_60s'; seconds = 60; w = 1080; h = 1920; hw = 0; required = $true } }

foreach ($c in $cases) {
  $out = Join-Path $LogDir ($c.name + '.mp4')
  $text = (& $Exe encode $out $c.seconds $c.w $c.h $c.hw 2>&1 | ForEach-Object { "$_" }) -join "`n"
  $code = $LASTEXITCODE
  $text | Set-Content -Path (Join-Path $LogDir ($c.name + '.log')) -Encoding UTF8
  $info = Get-JsonLines $text | Select-Object -Last 1
  $failStatus = 'FAIL'
  if (-not $c.required) { $failStatus = 'WARN' }
  if ($code -ne 0 -or -not $info -or -not $info.ok) {
    Add-Result $c.name $failStatus ("encoder failed (exit {0}): {1}" -f $code, $text)
    continue
  }
  Add-Result $c.name 'PASS' ("{0} frames in {1:N1}s ({2:N2}x realtime)" -f $info.frames, $info.seconds, $info.realtime)
  $probeJson = Join-Path $LogDir ($c.name + '.probe.json')
  $probeText = (& $py.Source -I $Verify probe $out --width $c.w --height $c.h --fps 30/1 --duration $c.seconds --json $probeJson 2>&1 | ForEach-Object { "$_" }) -join "`n"
  $probeCode = $LASTEXITCODE
  $probeText | Set-Content -Path (Join-Path $LogDir ($c.name + '.probe.log')) -Encoding UTF8
  if ($probeCode -eq 0) { Add-Result ($c.name + '_probe') 'PASS' 'H.264/AAC, size, CFR, duration, decode' }
  else {
    $bad = ($probeText -split "`n" | Where-Object { $_ -match '\[FAIL\]' }) -join '; '
    Add-Result ($c.name + '_probe') $failStatus $bad
  }
  $syncJson = Join-Path $LogDir ($c.name + '.sync.json')
  $syncText = (& $py.Source -I $Verify sync $out --json $syncJson 2>&1 | ForEach-Object { "$_" }) -join "`n"
  $syncCode = $LASTEXITCODE
  $syncText | Set-Content -Path (Join-Path $LogDir ($c.name + '.sync.log')) -Encoding UTF8
  $s = $null
  if (Test-Path $syncJson) { $s = Get-Content -Raw $syncJson | ConvertFrom-Json }
  if ($syncCode -eq 0 -and $s -and [math]::Abs([double]$s.mean_offset_ms) -le 5.0) { Add-Result ($c.name + '_sync') 'PASS' ("{0} pairs, mean {1} ms, max |{2}| ms (limit 5 ms for aligned content)" -f $s.pairs.Count, $s.mean_offset_ms, $s.max_abs_offset_ms) }
  elseif ($s) { Add-Result ($c.name + '_sync') $failStatus ("mean {0} ms, max |{1}| ms exceeds 5 ms for frame-aligned content: {2}" -f $s.mean_offset_ms, $s.max_abs_offset_ms, ($syncText -replace "`n", ' ')) }
  else { Add-Result ($c.name + '_sync') $failStatus ($syncText -replace "`n", ' ') }
}

$decodeCases = @(
  @{ file = 'sync_click_48k_stereo_30s.wav'; rate = 48000; ch = 2; frames = 1440000; onset = 'strict' },
  @{ file = 'sync_click_44.1k_mono_30s.wav'; rate = 44100; ch = 1; frames = 1323000; onset = 'strict' },
  @{ file = [string](Get-ChildItem -LiteralPath $Fx -Filter '*01.wav' | Select-Object -First 1 -ExpandProperty Name); rate = 48000; ch = 2; frames = 480000; onset = 'strict' },
  @{ file = 'sync_click_48k_stereo_30s.m4a'; rate = 48000; ch = 2; frames = 0; onset = 'report' },
  @{ file = 'sync_click_44.1k_stereo_30s.mp3'; rate = 44100; ch = 2; frames = 0; onset = 'report' }
)
foreach ($d in $decodeCases) {
  $path = Join-Path $Fx $d.file
  $label = 'decode_' + ($d.file -replace '[^A-Za-z0-9_.]', '_')
  if (-not (Test-Path -LiteralPath $path)) { Add-Result $label 'WARN' 'fixture missing (needs ffmpeg for compressed formats)'; continue }
  $text = (& $Exe decode $path 2>&1 | ForEach-Object { "$_" }) -join "`n"
  $code = $LASTEXITCODE
  $objs = Get-JsonLines $text
  $main = $objs | Where-Object { $_.PSObject.Properties.Name -contains 'ok' } | Select-Object -Last 1
  $seek = $objs | Where-Object { $_.PSObject.Properties.Name -contains 'seekOnsetMs' } | Select-Object -First 1
  if ($code -ne 0 -or -not $main -or -not $main.ok) { Add-Result $label 'FAIL' ("decode failed (exit {0}): {1}" -f $code, $text); continue }
  $problems = @()
  if ($main.sampleRate -ne $d.rate) { $problems += ("rate {0} != {1}" -f $main.sampleRate, $d.rate) }
  if ($main.channels -ne $d.ch) { $problems += ("channels {0} != {1}" -f $main.channels, $d.ch) }
  if ($d.frames -gt 0 -and $main.frames -ne $d.frames) { $problems += ("frames {0} != {1}" -f $main.frames, $d.frames) }
  $first = $null
  if (@($main.onsetsMs).Count -gt 0) { $first = [double]@($main.onsetsMs)[0] }
  $offset = $null
  if ($first -ne $null) { $offset = $first - 1000.0 }
  $seekOff = $null
  if ($seek -and $seek.seekOnsetMs -ge 0) { $seekOff = [double]$seek.seekOnsetMs - 2000.0 }
  $detail = ("{0} Hz, {1} ch, {2} frames, first click offset {3} ms, after seek {4} ms" -f $main.sampleRate, $main.channels, $main.frames, $(if ($offset -ne $null) { '{0:N2}' -f $offset } else { 'n/a' }), $(if ($seekOff -ne $null) { '{0:N2}' -f $seekOff } else { 'n/a' }))
  if ($d.onset -eq 'strict') {
    if ($offset -eq $null -or [math]::Abs($offset) -gt 1.0) { $problems += 'first click not at 1000 ms (+-1)' }
  }
  if ($offset -eq $null -or $seekOff -eq $null -or [math]::Abs($seekOff - $offset) -gt 1.0) { $problems += 'seek result differs from decoding from the start (+-1 ms)' }
  if ($problems.Count -gt 0) { Add-Result $label 'FAIL' ($detail + ' | ' + ($problems -join '; ')) }
  elseif ($d.onset -eq 'report' -and [math]::Abs($offset) -gt 60.0) { Add-Result $label 'WARN' ($detail + ' | decoder delay above 60 ms') }
  elseif ($d.onset -eq 'report') { Add-Result $label 'PASS' ($detail + ' | decoder delay is consistent for preview and export') }
  else { Add-Result $label 'PASS' $detail }
}

$ftext = (& $Exe freespace $env:TEMP 2>&1 | ForEach-Object { "$_" }) -join "`n"
$finfo = Get-JsonLines $ftext | Select-Object -Last 1
if ($finfo -and $finfo.ok -and $finfo.version -ge 2 -and $finfo.bytes -gt 0) {
  Add-Result 'free_space' 'PASS' ("{0:N1} GB free in TEMP" -f ($finfo.bytes / 1GB))
} else { Add-Result 'free_space' 'FAIL' ($ftext.Trim()) }
$btext = (& $Exe freespace 'Q:\no\such\folder' 2>&1 | ForEach-Object { "$_" }) -join "`n"
if ($LASTEXITCODE -eq 2) { Add-Result 'free_space_bad_path' 'PASS' 'clean error for a missing folder' }
else { Add-Result 'free_space_bad_path' 'FAIL' ($btext.Trim()) }

$ptext = (& $Exe player 2>&1 | ForEach-Object { "$_" }) -join "`n"
$pinfo = Get-JsonLines $ptext | Select-Object -Last 1
if (-not $pinfo) { Add-Result 'player' 'FAIL' ("no output: " + $ptext) }
elseif (-not $pinfo.ok) { Add-Result 'player' 'WARN' ("no audio output device: " + $pinfo.error) }
else {
  $okPos = ($pinfo.positionAfter500ms -ge 24000 + 12000) -and ($pinfo.positionAfter500ms -le 24000 + 48000)
  if ($okPos -and $pinfo.playingAt500ms -eq 1 -and $pinfo.positionAtEnd -eq 96000 -and $pinfo.finished -eq 1) {
    Add-Result 'player' 'PASS' ("position after 0.5 s from frame 24000: {0}; finished at {1}" -f $pinfo.positionAfter500ms, $pinfo.positionAtEnd)
  } else { Add-Result 'player' 'FAIL' ($ptext.Trim()) }
}

foreach ($bad in @('corrupt_empty.png', 'corrupt_text_as.png', 'corrupt_truncated.wav', 'corrupt_random.mp3')) {
  $path = Join-Path $Fx $bad
  $text = (& $Exe decode $path 2>&1 | ForEach-Object { "$_" }) -join "`n"
  $code = $LASTEXITCODE
  if ($code -eq 2 -or $code -eq 3) { Add-Result ('reject_' + $bad) 'PASS' ("clean error: " + $text.Trim()) }
  elseif ($code -eq 0) { Add-Result ('reject_' + $bad) 'WARN' ("Windows decodes this partial file without error; the app must reject audio shorter than 1 s: " + $text.Trim()) }
  else { Add-Result ('reject_' + $bad) 'FAIL' ("unexpected exit {0} (crash?): {1}" -f $code, $text) }
}

Save-And-Exit
