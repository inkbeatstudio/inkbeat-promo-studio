[CmdletBinding()]
param()

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Continue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$RepoRoot = Split-Path -Parent $PSScriptRoot
$App = Join-Path $RepoRoot 'apps\studio'
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$Out = Join-Path $RepoRoot ("build-logs\e2e-" + $Stamp)
$Fx = Join-Path $RepoRoot 'build-e2e\fixtures'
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
  if ($failed.Count -gt 0) { Write-Host ("E2E export NOT passed: {0} failing check(s)" -f $failed.Count) -ForegroundColor Red; exit 1 }
  Write-Host 'E2E export: all checks PASS' -ForegroundColor Green
  exit 0
}

$py = Get-Command python -ErrorAction SilentlyContinue
if (-not $py) { $py = Get-Command py -ErrorAction SilentlyContinue }
if (-not $py) { Add-Result 'python' 'FAIL' 'python not found'; Save-And-Exit }
$Verify = Join-Path $PSScriptRoot 'verify\inkbeat_verify.py'
$null = & $py.Source -I $Verify fixtures --out $Fx 2>&1
if (-not (Test-Path (Join-Path $Fx 'fixtures_manifest.json'))) { Add-Result 'fixtures' 'FAIL' 'fixture generation failed'; Save-And-Exit }
Add-Result 'fixtures' 'PASS' $Fx

Push-Location $App
$log = Join-Path $Out 'flutter-integration-test.log'
& flutter test integration_test\export_e2e_test.dart -d windows --reporter expanded "--dart-define=INKBEAT_FIXTURES=$Fx" "--dart-define=INKBEAT_E2E_OUT=$Out" 2>&1 | ForEach-Object { "$_" } | Tee-Object -FilePath $log | Out-Host
$code = $LASTEXITCODE
Pop-Location
if ($code -eq 0) { Add-Result 'integration_test' 'PASS' 'all export scenarios completed in the Windows app' }
else { Add-Result 'integration_test' 'FAIL' "flutter test exit $code, see flutter-integration-test.log" }

$reportPath = Join-Path $Out 'e2e_report.json'
if (-not (Test-Path $reportPath)) { Add-Result 'report' 'FAIL' 'e2e_report.json missing'; Save-And-Exit }
$report = Get-Content -Raw -Encoding UTF8 $reportPath | ConvertFrom-Json

$checks = @(
  @{ key = 'sync_1080_30s'; sync = $true; dark = $true },
  @{ key = 'sync_1080_60s'; sync = $true; dark = $true },
  @{ key = 'trim_720_15s'; sync = $true; dark = $true },
  @{ key = 'cover_title_mp3_15s'; sync = $false; dark = $false },
  @{ key = 'template_spectrum_15s'; sync = $false; dark = $false },
  @{ key = 'campaign_1'; sync = $false; dark = $false },
  @{ key = 'campaign_2'; sync = $false; dark = $false },
  @{ key = 'campaign_3'; sync = $false; dark = $false }
)
foreach ($c in $checks) {
  $entry = $null
  if ($report.PSObject.Properties.Name -contains $c.key) { $entry = $report.($c.key) }
  if (-not $entry -or -not $entry.ok) {
    $err = 'no result'
    if ($entry -and ($entry.PSObject.Properties.Name -contains 'error')) { $err = $entry.error }
    Add-Result $c.key 'FAIL' $err
    continue
  }
  $seconds = [double]$entry.durationUs / 1000000.0
  Add-Result $c.key 'PASS' ("{0} frames in {1:N1}s ({2:N2}x realtime), hardware={3}, clipped={4}" -f $entry.frames, $entry.seconds, ($seconds / [math]::Max(0.001, [double]$entry.seconds)), $entry.hardware, $entry.clippedSamples)
  $probeJson = Join-Path $Out ($c.key + '.probe.json')
  $probeArgs = @('-I', $Verify, 'probe', $entry.path, '--width', $entry.width, '--height', $entry.height, '--fps', '30/1', '--duration', $seconds, '--json', $probeJson)
  if ($c.dark) { $probeArgs += '--allow-black' }
  $probeText = (& $py.Source @probeArgs 2>&1 | ForEach-Object { "$_" }) -join "`n"
  $probeCode = $LASTEXITCODE
  $probeText | Set-Content -Path (Join-Path $Out ($c.key + '.probe.log')) -Encoding UTF8
  if ($probeCode -eq 0) { Add-Result ($c.key + '_probe') 'PASS' 'independent probe: H.264/AAC, size, CFR, duration, decode, not black, not silent' }
  else { Add-Result ($c.key + '_probe') 'FAIL' (($probeText -split "`n" | Where-Object { $_ -match '\[FAIL\]' }) -join '; ') }
  if ($c.sync) {
    $syncJson = Join-Path $Out ($c.key + '.sync.json')
    $syncText = (& $py.Source -I $Verify sync $entry.path --json $syncJson 2>&1 | ForEach-Object { "$_" }) -join "`n"
    $s = $null
    if (Test-Path $syncJson) { $s = Get-Content -Raw -Encoding UTF8 $syncJson | ConvertFrom-Json }
    if ($LASTEXITCODE -eq 0 -and $s -and [math]::Abs([double]$s.mean_offset_ms) -le 5.0) { Add-Result ($c.key + '_sync') 'PASS' ("{0} pairs, mean {1} ms, max |{2}| ms" -f $s.pairs.Count, $s.mean_offset_ms, $s.max_abs_offset_ms) }
    elseif ($s) { Add-Result ($c.key + '_sync') 'FAIL' ("mean {0} ms, max |{1}| ms (limit 5 ms): {2}" -f $s.mean_offset_ms, $s.max_abs_offset_ms, ($syncText -replace "`n", ' ')) }
    else { Add-Result ($c.key + '_sync') 'FAIL' ($syncText -replace "`n", ' ') }
  }
}
foreach ($k in @('cancel', 'no_space', 'no_audio')) {
  if ($report.PSObject.Properties.Name -contains $k -and $report.$k.ok) { Add-Result $k 'PASS' (($report.$k | ConvertTo-Json -Compress)) }
  else { Add-Result $k 'FAIL' 'scenario failed, see flutter-integration-test.log' }
}
Save-And-Exit
