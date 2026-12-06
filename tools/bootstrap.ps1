[CmdletBinding()]
param(
  [string]$Org = 'app.inkbeat',
  [switch]$Android,
  [switch]$SkipWindows
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Continue'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$App = Join-Path $RepoRoot 'apps\studio'
$Stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$LogDir = Join-Path $RepoRoot ("build-logs\m0-" + $Stamp)
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$Summary = [ordered]@{ timestamp = (Get-Date).ToString('o'); org = $Org; steps = @() }
$AppId = "$Org.inkbeat_studio"

function Invoke-Step([string]$Name, [string]$Exe, [string[]]$StepArgs, [string]$WorkDir) {
  $log = Join-Path $LogDir ("{0}.log" -f $Name)
  Write-Host ("==> {0}: {1} {2}" -f $Name, $Exe, ($StepArgs -join ' ')) -ForegroundColor Cyan
  $sw = [Diagnostics.Stopwatch]::StartNew()
  Push-Location $WorkDir
  try {
    & $Exe @StepArgs 2>&1 | ForEach-Object { "$_" } | Tee-Object -FilePath $log | Out-Host
    $code = $LASTEXITCODE
  } catch {
    $_.Exception.Message | Tee-Object -FilePath $log -Append | Out-Host
    $code = -1
  } finally { Pop-Location }
  $sw.Stop()
  $status = 'PASS'
  if ($code -ne 0) { $status = 'FAIL' }
  $script:Summary.steps += [ordered]@{ step = $Name; status = $status; exitCode = $code; seconds = [math]::Round($sw.Elapsed.TotalSeconds, 1); log = (Split-Path -Leaf $log) }
  Write-Host ("<== {0}: {1} ({2:N1}s)" -f $Name, $status, $sw.Elapsed.TotalSeconds) -ForegroundColor $(if ($status -eq 'PASS') { 'Green' } else { 'Red' })
  return ($code -eq 0)
}

function Add-Result([string]$Name, [bool]$Ok, [string]$Detail) {
  $status = 'PASS'
  if (-not $Ok) { $status = 'FAIL' }
  $script:Summary.steps += [ordered]@{ step = $Name; status = $status; detail = $Detail }
  Write-Host ("[{0}] {1}: {2}" -f $status, $Name, $Detail) -ForegroundColor $(if ($Ok) { 'Green' } else { 'Red' })
}

function Save-Summary {
  $path = Join-Path $LogDir 'summary.json'
  $script:Summary | ConvertTo-Json -Depth 5 | Set-Content -Path $path -Encoding UTF8
  Write-Host ("Summary: {0}" -f $path)
}

$toolchain = Get-Content -Raw -Path (Join-Path $PSScriptRoot 'toolchain.json') | ConvertFrom-Json
$fv = (& flutter --version --machine 2>&1 | ForEach-Object { "$_" }) -join "`n"
$i = $fv.IndexOf('{')
$ver = $null
if ($i -ge 0) { try { $ver = ($fv.Substring($i) | ConvertFrom-Json) } catch { } }
if (-not $ver) { Add-Result 'flutter_version' $false 'flutter not runnable'; Save-Summary; exit 1 }
Add-Result 'flutter_version' ($ver.frameworkVersion -eq $toolchain.flutter.version) ("found {0}, pinned {1}" -f $ver.frameworkVersion, $toolchain.flutter.version)

$before = (& git -C $RepoRoot status --porcelain -- apps/studio/lib apps/studio/test apps/studio/pubspec.yaml) -join "`n"
$ok = Invoke-Step 'flutter_create' 'flutter' @('create', '--platforms=windows,android,ios', '--org', $Org, '--project-name', 'inkbeat_studio', '.') $App
$after = (& git -C $RepoRoot status --porcelain -- apps/studio/lib apps/studio/test apps/studio/pubspec.yaml) -join "`n"
if ($before -ne $after) {
  Add-Result 'sources_untouched' $false "flutter create changed tracked sources:`n$after`nRestore with: git checkout -- apps/studio/lib apps/studio/test apps/studio/pubspec.yaml"
  Save-Summary; exit 1
}
Add-Result 'sources_untouched' $true 'lib/, test/, pubspec.yaml unchanged'

$gradle = Get-ChildItem (Join-Path $App 'android\app') -Filter 'build.gradle*' -ErrorAction SilentlyContinue | Select-Object -First 1
if ($gradle) {
  $minSdkLine = (Select-String -Path $gradle.FullName -Pattern 'minSdk' | Select-Object -First 1)
  if ($minSdkLine) { Add-Result 'android_min_sdk_line' $true $minSdkLine.Line.Trim() }
}

$null = Invoke-Step 'pub_get' 'flutter' @('pub', 'get') $App
$null = Invoke-Step 'analyze' 'flutter' @('analyze', '--no-fatal-infos') $App
$null = Invoke-Step 'test' 'flutter' @('test', '--reporter', 'expanded') $App
$Core = Join-Path $RepoRoot 'packages\project_core'
$null = Invoke-Step 'core_pub_get' 'flutter' @('pub', 'get') $Core
$null = Invoke-Step 'core_analyze' 'flutter' @('analyze', '--no-fatal-infos') $Core
$null = Invoke-Step 'core_test' 'flutter' @('test', '--reporter', 'expanded') $Core

$py = (Get-Command python -ErrorAction SilentlyContinue)
if (-not $py) { $py = (Get-Command py -ErrorAction SilentlyContinue) }
if ($py) {
  $null = Invoke-Step 'license_audit' $py.Source @('-I', (Join-Path $PSScriptRoot 'verify\inkbeat_verify.py'), 'licenses', '--app', $App,
    '--json', (Join-Path $LogDir 'licenses.json'), '--markdown', (Join-Path $LogDir 'licenses.md')) $RepoRoot
} else { Add-Result 'license_audit' $false 'python not found' }

if (-not $SkipWindows) {
  if (Invoke-Step 'build_windows' 'flutter' @('build', 'windows', '--release') $App) {
    $exe = Join-Path $App 'build\windows\x64\runner\Release\inkbeat_studio.exe'
    if (Test-Path $exe) {
      $p = Start-Process -FilePath $exe -PassThru
      Start-Sleep -Seconds 8
      $p.Refresh()
      $alive = -not $p.HasExited
      $hwnd = 0
      if ($alive) { $hwnd = [int64]$p.MainWindowHandle }
      Add-Result 'run_windows' ($alive -and $hwnd -ne 0) ("alive={0} mainWindow=0x{1:X} workingSetMB={2}" -f $alive, $hwnd, $(if ($alive) { [math]::Round($p.WorkingSet64 / 1MB) } else { 0 }))
      if ($alive) { $null = $p.CloseMainWindow(); Start-Sleep -Seconds 2; if (-not $p.HasExited) { $p.Kill() } }
      $size = (Get-ChildItem (Split-Path $exe) -Recurse | Measure-Object -Property Length -Sum).Sum
      Add-Result 'windows_bundle_size' $true ("{0:N1} MB" -f ($size / 1MB))
    } else { Add-Result 'run_windows' $false "exe not found: $exe" }
  }
}

if ($Android) {
  if (Invoke-Step 'build_apk' 'flutter' @('build', 'apk', '--release') $App) {
    $apk = Join-Path $App 'build\app\outputs\flutter-apk\app-release.apk'
    Add-Result 'apk_size' (Test-Path $apk) ("{0:N1} MB (debug-signed, local testing only)" -f ((Get-Item $apk -ErrorAction SilentlyContinue).Length / 1MB))
    $sdkRoot = $env:ANDROID_HOME
    if (-not $sdkRoot) { $sdkRoot = $env:ANDROID_SDK_ROOT }
    if (-not $sdkRoot) { $sdkRoot = Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
    $adb = Join-Path $sdkRoot 'platform-tools\adb.exe'
    $devs = @()
    if (Test-Path $adb) { $devs = @((& $adb devices) | Where-Object { $_ -match "`tdevice$" } | ForEach-Object { ($_ -split "`t")[0] }) }
    if ($devs.Count -eq 0) {
      Add-Result 'run_android' $false 'BLOCKED: no authorized Android device connected'
    } else {
      $dev = $devs[0]
      $null = Invoke-Step 'adb_install' $adb @('-s', $dev, 'install', '-r', $apk) $RepoRoot
      & $adb -s $dev logcat -c | Out-Null
      & $adb -s $dev shell monkey -p $AppId -c android.intent.category.LAUNCHER 1 | Out-Null
      Start-Sleep -Seconds 8
      $procId = ((& $adb -s $dev shell pidof $AppId) -join '').Trim()
      $crash = ((& $adb -s $dev logcat -d -b crash) -join "`n")
      (& $adb -s $dev logcat -d) | Set-Content -Path (Join-Path $LogDir 'android-logcat.log') -Encoding UTF8
      Add-Result 'run_android' (($procId -ne '') -and ($crash -notmatch [regex]::Escape($AppId))) ("device={0} pid={1} crashBufferMentionsApp={2}" -f $dev, $procId, ($crash -match [regex]::Escape($AppId)))
      & $adb -s $dev shell am force-stop $AppId | Out-Null
    }
  }
}

Save-Summary
$failed = @($Summary.steps | Where-Object { $_.status -eq 'FAIL' })
if ($failed.Count -gt 0) {
  Write-Host ("M0 gate NOT passed: {0} failing step(s): {1}" -f $failed.Count, (($failed | ForEach-Object { $_.step }) -join ', ')) -ForegroundColor Red
  exit 1
}
Write-Host 'M0 gate steps all PASS on this machine. Commit build-logs summary into STATUS.md (not the logs folder).' -ForegroundColor Green
exit 0
