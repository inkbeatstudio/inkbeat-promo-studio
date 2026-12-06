[CmdletBinding()]
param()

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Continue'
$RepoRoot = Split-Path -Parent $PSScriptRoot
$Report = [ordered]@{ tool = 'inkbeat-doctor'; version = '0.1.0'; timestamp = (Get-Date).ToString('o'); checks = @() }
$script:Failures = 0

function Add-Check([string]$Name, [string]$Status, [string]$Detail) {
  $script:Report.checks += [ordered]@{ name = $Name; status = $Status; detail = $Detail }
  if ($Status -eq 'FAIL') { $script:Failures++ }
  $color = 'Gray'
  if ($Status -eq 'PASS') { $color = 'Green' } elseif ($Status -eq 'WARN') { $color = 'Yellow' } elseif ($Status -eq 'FAIL') { $color = 'Red' }
  Write-Host ("[{0}] {1}: {2}" -f $Status, $Name, $Detail) -ForegroundColor $color
}

function Get-ToolOutput([string]$Exe, [string[]]$ToolArgs) {
  try {
    $out = & $Exe @ToolArgs 2>&1 | ForEach-Object { "$_" }
    return [pscustomobject]@{ ok = ($LASTEXITCODE -eq 0); text = ($out -join "`n") }
  } catch {
    return [pscustomobject]@{ ok = $false; text = $_.Exception.Message }
  }
}

$toolchain = $null
try { $toolchain = Get-Content -Raw -Path (Join-Path $PSScriptRoot 'toolchain.json') | ConvertFrom-Json } catch { }

$os = Get-CimInstance Win32_OperatingSystem
$build = [int]$os.BuildNumber
$osDetail = "{0} build {1} {2}" -f $os.Caption, $os.BuildNumber, $os.OSArchitecture
if ($os.OSArchitecture -notmatch '64') { Add-Check 'os' 'FAIL' "$osDetail (Flutter needs 64-bit)" }
elseif ($build -lt 17763) { Add-Check 'os' 'FAIL' "$osDetail (need Windows 10 1809 / LTSC 2019 build 17763 or newer)" }
else { Add-Check 'os' 'PASS' $osDetail }
if ($os.Caption -match '\bN\b') { Add-Check 'os_n_edition' 'WARN' 'Windows N edition: install Media Feature Pack or H.264/AAC export is unavailable' }

$cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1)
$ramGb = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
Add-Check 'cpu' 'INFO' ("{0}, {1} cores / {2} threads" -f $cpu.Name.Trim(), $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors)
if ($ramGb -lt 7.5) { Add-Check 'ram' 'WARN' "$ramGb GB (8 GB baseline)" } else { Add-Check 'ram' 'PASS' "$ramGb GB" }
foreach ($gpu in (Get-CimInstance Win32_VideoController)) {
  Add-Check 'gpu' 'INFO' ("{0}, driver {1} ({2})" -f $gpu.Name, $gpu.DriverVersion, $gpu.DriverDate)
}
$drive = (Get-Item $RepoRoot).PSDrive
$freeGb = [math]::Round($drive.Free / 1GB, 1)
if ($freeGb -lt 20) { Add-Check 'disk_free' 'WARN' "$freeGb GB free on $($drive.Name): (Flutter+Android+VS need ~20 GB)" } else { Add-Check 'disk_free' 'PASS' "$freeGb GB free on $($drive.Name):" }
if ($RepoRoot -match '\s|[^\x00-\x7F]') { Add-Check 'repo_path' 'WARN' "Repository path has spaces/non-ASCII; some native toolchains break: $RepoRoot" } else { Add-Check 'repo_path' 'PASS' $RepoRoot }

$git = Get-Command git -ErrorAction SilentlyContinue
if ($git) { Add-Check 'git' 'PASS' (Get-ToolOutput 'git' @('--version')).text } else { Add-Check 'git' 'FAIL' 'git not on PATH' }

$flutter = Get-Command flutter -ErrorAction SilentlyContinue
if (-not $flutter) {
  Add-Check 'flutter' 'FAIL' 'flutter not on PATH (install pinned version from tools/toolchain.json)'
} else {
  $fv = Get-ToolOutput 'flutter' @('--version', '--machine')
  $parsed = $null
  try { $jsonStart = $fv.text.IndexOf('{'); if ($jsonStart -ge 0) { $parsed = $fv.text.Substring($jsonStart) | ConvertFrom-Json } } catch { }
  if ($parsed) {
    $detail = "{0} ({1}) framework {2} dart {3}" -f $parsed.frameworkVersion, $parsed.channel, $parsed.frameworkRevision.Substring(0, 12), $parsed.dartSdkVersion
    if ($toolchain -and $parsed.frameworkVersion -ne $toolchain.flutter.version) {
      Add-Check 'flutter' 'WARN' "$detail - pinned is $($toolchain.flutter.version)"
    } else { Add-Check 'flutter' 'PASS' $detail }
  } else { Add-Check 'flutter' 'WARN' ("could not parse 'flutter --version --machine': " + $fv.text.Substring(0, [math]::Min(300, $fv.text.Length))) }
}

$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (Test-Path $vswhere) {
  $vs = Get-ToolOutput $vswhere @('-latest', '-products', '*', '-format', 'json')
  $vsInfo = $null
  try { $vsInfo = $vs.text | ConvertFrom-Json } catch { }
  if ($vsInfo -and @($vsInfo).Count -gt 0) {
    $v = @($vsInfo)[0]
    Add-Check 'visual_studio' 'INFO' ("{0} {1} at {2}" -f $v.displayName, $v.installationVersion, $v.installationPath)
    $required = [ordered]@{
      'Microsoft.VisualStudio.Workload.NativeDesktop' = 'Desktop development with C++ (workload)'
      'Microsoft.VisualStudio.Component.VC.Tools.x86.x64' = 'MSVC x64/x86 build tools'
      'Microsoft.VisualStudio.Component.VC.CMake.Project' = 'C++ CMake tools for Windows'
    }
    $missing = @()
    foreach ($id in $required.Keys) {
      $hit = Get-ToolOutput $vswhere @('-latest', '-products', '*', '-requires', $id, '-property', 'instanceId')
      if (-not $hit.text.Trim()) { $missing += ("{0} [{1}]" -f $required[$id], $id) }
    }
    $sdkHit = Get-ToolOutput $vswhere @('-latest', '-products', '*', '-requires', 'Microsoft.VisualStudio.Component.Windows10SDK', 'Microsoft.VisualStudio.Component.Windows11SDK.*', '-requiresAny', '-property', 'instanceId')
    if (-not $sdkHit.text.Trim()) { Add-Check 'visual_studio_sdk' 'WARN' 'Windows 10/11 SDK component not reported by vswhere (check in Visual Studio Installer)' }
    if ($missing.Count -eq 0) { Add-Check 'visual_studio_cpp' 'PASS' 'all components required by Flutter are installed' }
    else { Add-Check 'visual_studio_cpp' 'FAIL' ("Visual Studio Installer > Modify > add: " + ($missing -join '; ')) }
  } else { Add-Check 'visual_studio_cpp' 'FAIL' 'No Visual Studio installation found' }
} else { Add-Check 'visual_studio_cpp' 'FAIL' 'vswhere.exe not found: install Visual Studio 2022 Community with Desktop development with C++' }

$kits = $null
try { $kits = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots' -ErrorAction Stop } catch { }
if ($kits -and $kits.PSObject.Properties.Name -contains 'KitsRoot10') {
  $sdks = @(Get-ChildItem (Join-Path $kits.KitsRoot10 'Include') -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name)
  Add-Check 'windows_sdk' 'PASS' ("Windows 10/11 SDK: " + ($sdks -join ', '))
} else { Add-Check 'windows_sdk' 'FAIL' 'Windows 10/11 SDK not found' }

$devMode = $null
try { $devMode = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' -ErrorAction Stop).AllowDevelopmentWithoutDevLicense } catch { }
if ($devMode -eq 1) { Add-Check 'developer_mode' 'PASS' 'enabled' } else { Add-Check 'developer_mode' 'WARN' 'disabled: Flutter plugins need symlinks (Settings > For developers > Developer Mode)' }

$java = Get-Command java -ErrorAction SilentlyContinue
if ($env:JAVA_HOME) { Add-Check 'java_home' 'INFO' $env:JAVA_HOME }
if ($java) {
  $jv = (Get-ToolOutput 'java' @('-version')).text -split "`n" | Select-Object -First 1
  Add-Check 'java' 'INFO' $jv
} else { Add-Check 'java' 'WARN' 'java not on PATH (Flutter can use Android Studio bundled JBR)' }

$sdkRoot = $env:ANDROID_HOME
if (-not $sdkRoot) { $sdkRoot = $env:ANDROID_SDK_ROOT }
if (-not $sdkRoot) { $sdkRoot = Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
$adb = Join-Path $sdkRoot 'platform-tools\adb.exe'
if (Test-Path $adb) {
  $platforms = @(Get-ChildItem (Join-Path $sdkRoot 'platforms') -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name)
  $buildTools = @(Get-ChildItem (Join-Path $sdkRoot 'build-tools') -Directory -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name)
  Add-Check 'android_sdk' 'PASS' ("{0}; platforms: {1}; build-tools: {2}" -f $sdkRoot, ($platforms -join ','), ($buildTools -join ','))
  $devs = (Get-ToolOutput $adb @('devices')).text -split "`n" | Where-Object { $_ -match "`tdevice$" } | ForEach-Object { ($_ -split "`t")[0] }
  if (-not $devs) { Add-Check 'android_device' 'WARN' 'No authorized device (enable USB debugging, accept the RSA prompt)' }
  foreach ($d in $devs) {
    $prop = { param($k) ((Get-ToolOutput $adb @('-s', $d, 'shell', 'getprop', $k)).text).Trim() }
    $model = & $prop 'ro.product.model'
    $rel = & $prop 'ro.build.version.release'
    $api = & $prop 'ro.build.version.sdk'
    $soc = & $prop 'ro.soc.model'
    $abi = & $prop 'ro.product.cpu.abilist'
    $status = 'PASS'
    if ([int]$api -lt 24) { $status = 'FAIL' }
    Add-Check 'android_device' $status ("{0}: {1}, Android {2} (API {3}), SoC {4}, ABIs {5}" -f $d, $model, $rel, $api, $soc, $abi)
    $xml = (Get-ToolOutput $adb @('-s', $d, 'shell', 'cat /vendor/etc/media_codecs*.xml /system/etc/media_codecs*.xml 2>/dev/null')).text
    $enc = [regex]::Matches($xml, '<MediaCodec\s+name="([^"]+)"\s+type="video/avc"') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -match 'enc' } | Select-Object -Unique
    $aac = [regex]::Matches($xml, '<MediaCodec\s+name="([^"]+)"\s+type="audio/mp4a-latm"') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -match 'enc' } | Select-Object -Unique
    Add-Check 'android_codecs' 'INFO' ("{0}: AVC encoders [{1}]; AAC encoders [{2}] (from XML, informative)" -f $d, (@($enc) -join ', '), (@($aac) -join ', '))
  }
} else { Add-Check 'android_sdk' 'WARN' "adb not found under $sdkRoot (needed later for the Android stage)" }

$mfSource = @'
using System;
using System.Runtime.InteropServices;
public static class InkBeatMfProbe {
  [StructLayout(LayoutKind.Sequential)]
  public struct MFT_REGISTER_TYPE_INFO { public Guid guidMajorType; public Guid guidSubtype; }
  [DllImport("mfplat.dll", ExactSpelling = true)] static extern int MFStartup(uint version, uint flags);
  [DllImport("mfplat.dll", ExactSpelling = true)] static extern int MFShutdown();
  [DllImport("mfplat.dll", ExactSpelling = true)]
  static extern int MFTEnumEx(Guid category, uint flags, IntPtr inputType, IntPtr outputType, out IntPtr activates, out uint count);
  [UnmanagedFunctionPointer(CallingConvention.StdCall)]
  delegate int GetAllocatedStringFn(IntPtr self, ref Guid key, out IntPtr value, out uint length);
  [UnmanagedFunctionPointer(CallingConvention.StdCall)]
  delegate uint ReleaseFn(IntPtr self);

  public static readonly Guid VideoEncoder = new Guid("f79eac7d-e545-4387-bdee-d647d7bde42a");
  public static readonly Guid AudioEncoder = new Guid("91c64bd0-f91e-4d8c-9276-db248279d975");
  public static readonly Guid MajorVideo = new Guid("73646976-0000-0010-8000-00AA00389B71");
  public static readonly Guid MajorAudio = new Guid("73647561-0000-0010-8000-00AA00389B71");
  public static readonly Guid SubH264 = new Guid("34363248-0000-0010-8000-00AA00389B71");
  public static readonly Guid SubAac = new Guid("00001610-0000-0010-8000-00AA00389B71");
  static Guid FriendlyName = new Guid("314ffbae-5b41-4c95-9c19-4e7d586face3");
  const uint SYNC = 0x1, ASYNC = 0x2, HARDWARE = 0x4, SORTANDFILTER = 0x40;

  public static int Startup() { return MFStartup(0x00020070, 0); }
  public static void Shutdown() { MFShutdown(); }

  public static string[] Enumerate(Guid category, Guid major, Guid sub, bool hardwareOnly) {
    var info = new MFT_REGISTER_TYPE_INFO { guidMajorType = major, guidSubtype = sub };
    IntPtr pInfo = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(MFT_REGISTER_TYPE_INFO)));
    try {
      Marshal.StructureToPtr(info, pInfo, false);
      uint flags = (hardwareOnly ? HARDWARE : (SYNC | ASYNC | HARDWARE)) | SORTANDFILTER;
      IntPtr arr; uint count;
      int hr = MFTEnumEx(category, flags, IntPtr.Zero, pInfo, out arr, out count);
      if (hr < 0) throw new COMException("MFTEnumEx failed", hr);
      var names = new string[count];
      for (int i = 0; i < count; i++) {
        IntPtr act = Marshal.ReadIntPtr(arr, i * IntPtr.Size);
        IntPtr vtbl = Marshal.ReadIntPtr(act);
        var getStr = (GetAllocatedStringFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vtbl, 13 * IntPtr.Size), typeof(GetAllocatedStringFn));
        var release = (ReleaseFn)Marshal.GetDelegateForFunctionPointer(Marshal.ReadIntPtr(vtbl, 2 * IntPtr.Size), typeof(ReleaseFn));
        IntPtr s; uint len;
        if (getStr(act, ref FriendlyName, out s, out len) >= 0 && s != IntPtr.Zero) {
          names[i] = Marshal.PtrToStringUni(s, (int)len);
          Marshal.FreeCoTaskMem(s);
        } else { names[i] = "(unnamed MFT)"; }
        release(act);
      }
      if (arr != IntPtr.Zero) Marshal.FreeCoTaskMem(arr);
      return names;
    } finally { Marshal.FreeHGlobal(pInfo); }
  }
}
'@
try {
  if (-not ('InkBeatMfProbe' -as [type])) { Add-Type -TypeDefinition $mfSource -Language CSharp -ErrorAction Stop }
  $hr = [InkBeatMfProbe]::Startup()
  if ($hr -lt 0) { throw ("MFStartup failed: 0x{0:X8}" -f $hr) }
  try {
    $h264All = [InkBeatMfProbe]::Enumerate([InkBeatMfProbe]::VideoEncoder, [InkBeatMfProbe]::MajorVideo, [InkBeatMfProbe]::SubH264, $false)
    $h264Hw = [InkBeatMfProbe]::Enumerate([InkBeatMfProbe]::VideoEncoder, [InkBeatMfProbe]::MajorVideo, [InkBeatMfProbe]::SubH264, $true)
    $aacAll = [InkBeatMfProbe]::Enumerate([InkBeatMfProbe]::AudioEncoder, [InkBeatMfProbe]::MajorAudio, [InkBeatMfProbe]::SubAac, $false)
    if ($h264All.Count -gt 0) { Add-Check 'mf_h264_encoder' 'PASS' ($h264All -join '; ') } else { Add-Check 'mf_h264_encoder' 'FAIL' 'No H.264 encoder MFT (Windows N without Media Feature Pack?)' }
    if ($h264Hw.Count -gt 0) { Add-Check 'mf_h264_hardware' 'INFO' ($h264Hw -join '; ') } else { Add-Check 'mf_h264_hardware' 'INFO' 'No hardware H.264 MFT; software encoder will be used (slower)' }
    if ($aacAll.Count -gt 0) { Add-Check 'mf_aac_encoder' 'PASS' ($aacAll -join '; ') } else { Add-Check 'mf_aac_encoder' 'FAIL' 'No AAC encoder MFT' }
  } finally { [InkBeatMfProbe]::Shutdown() }
} catch {
  Add-Check 'media_foundation' 'FAIL' ("Media Foundation probe failed: " + $_.Exception.Message)
}

$py = Get-Command python -ErrorAction SilentlyContinue
if (-not $py) { $py = Get-Command py -ErrorAction SilentlyContinue }
if ($py) { Add-Check 'python' 'INFO' (Get-ToolOutput $py.Source @('--version')).text } else { Add-Check 'python' 'WARN' 'Python 3.8+ not found (needed only for tools/verify)' }
$ffprobe = Get-Command ffprobe -ErrorAction SilentlyContinue
if ($ffprobe) { Add-Check 'ffprobe' 'INFO' ((Get-ToolOutput 'ffprobe' @('-version')).text -split "`n" | Select-Object -First 1) } else { Add-Check 'ffprobe' 'WARN' 'ffprobe/ffmpeg not found (needed only for tools/verify probe/sync)' }

$logDir = Join-Path $RepoRoot 'build-logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$Report.failures = $script:Failures
$path = Join-Path $logDir ("doctor-{0}.json" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
$Report | ConvertTo-Json -Depth 5 | Set-Content -Path $path -Encoding UTF8
Write-Host ""
Write-Host ("Report: {0}" -f $path)
if ($script:Failures -gt 0) { Write-Host ("{0} FAIL check(s) - fix before M0 gate." -f $script:Failures) -ForegroundColor Red; exit 1 }
Write-Host 'No FAIL checks.' -ForegroundColor Green
exit 0
