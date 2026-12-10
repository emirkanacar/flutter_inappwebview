<#
.SYNOPSIS
  Runs the opt-in Windows/WebView2 runtime diagnostics and collects evidence.

.DESCRIPTION
  From the repository root on a Windows machine with Visual Studio C++ tools,
  the WebView2 runtime and FVM:

    powershell -ExecutionPolicy Bypass -File tool\run_windows_diagnostics.ps1

  Steps (each is recorded as PASS, FAIL or SKIP):
    1. Environment: Windows build, CPU architecture, WebView2 runtime,
       Visual Studio and MSVC versions, MSVCP140.dll version, Flutter.
    2. Debug and release builds of the main example (#2839, #2575).
    3. Each integration_test/windows_*_diagnostic_test.dart file.
    4. The app-quit entry point (#2884, #2957), built in release mode and
       run -QuitRuns times; any non-zero exit code is a FAIL.
    5. Application Error and Windows Error Reporting events since the start.

  Everything goes to -OutDir (default build\windows_diagnostics\<timestamp>):
  one log per step and summary.txt, which lists every WINDOWS_DIAG line.
  The script never changes tracked files.
#>
param(
  [int]$Cycles = 20,
  [int]$QuitRuns = 5,
  [string]$OutDir = '',
  [switch]$SkipBuild,
  [string[]]$Only = @()
)

$ErrorActionPreference = 'Continue'
# powershell -File passes "-Only a,b" as one string; split it.
$Only = @($Only | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$root = Split-Path -Parent $PSScriptRoot
$example = Join-Path $root 'flutter_inappwebview_forge\example'
$started = Get-Date
if (-not $OutDir) {
  $OutDir = Join-Path $root ("build\windows_diagnostics\" + $started.ToString('yyyyMMdd-HHmmss'))
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$summary = Join-Path $OutDir 'summary.txt'
$results = [System.Collections.Generic.List[string]]::new()

function Write-Summary([string]$line) {
  Write-Host $line
  Add-Content -Path $summary -Value $line
}

function Invoke-Step([string]$name, [scriptblock]$body) {
  if ($Only.Count -gt 0 -and -not ($Only | Where-Object { $name -like "*$_*" })) {
    $results.Add("SKIP  $name")
    return
  }
  $log = Join-Path $OutDir (($name -replace '[^A-Za-z0-9_.-]', '_') + '.log')
  Write-Host "==> $name"
  $global:LASTEXITCODE = 0
  try {
    & $body *>&1 | Tee-Object -FilePath $log | Out-Host
    $code = $global:LASTEXITCODE
  } catch {
    $_ | Out-String | Add-Content -Path $log
    Write-Host $_
    $code = -1
  }
  $status = if ($code -eq 0) { 'PASS' } else { 'FAIL' }
  $results.Add(('{0}  {1} (exit {2}, log {3})' -f $status, $name, $code, (Split-Path -Leaf $log)))
}

# Prefer the repository's FVM SDK, then fvm, then flutter on PATH. The leading
# comma keeps a one-element array from being unrolled into a string.
function Get-Fvm {
  $sdk = Join-Path $root '.fvm\flutter_sdk\bin\flutter.bat'
  if (Test-Path $sdk) { return , @($sdk) }
  if (Get-Command fvm -ErrorAction SilentlyContinue) { return , @('fvm', 'flutter') }
  if (Get-Command flutter -ErrorAction SilentlyContinue) { return , @('flutter') }
  throw 'Flutter not found: install FVM (fvm install) or put flutter on PATH.'
}
$flutter = Get-Fvm
function Invoke-Flutter {
  param([Parameter(ValueFromRemainingArguments = $true)][string[]]$FlutterArgs)
  if ($flutter.Count -eq 2) { & $flutter[0] $flutter[1] @FlutterArgs } else { & $flutter[0] @FlutterArgs }
}

# 1. Environment ------------------------------------------------------------
Write-Summary "Windows diagnostics $($started.ToString('s'))"
$os = Get-CimInstance Win32_OperatingSystem
Write-Summary "os: $($os.Caption) $($os.Version) build $($os.BuildNumber)"
Write-Summary "arch: $env:PROCESSOR_ARCHITECTURE"
$wv2Keys = @(
  'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
  'HKLM:\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}',
  'HKCU:\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}'
)
$wv2 = $wv2Keys | ForEach-Object { (Get-ItemProperty $_ -ErrorAction SilentlyContinue).pv } | Where-Object { $_ } | Select-Object -First 1
Write-Summary "webview2-runtime: $(if ($wv2) { $wv2 } else { 'NOT FOUND' })"
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (Test-Path $vswhere) {
  & $vswhere -all -products * -format json | ConvertFrom-Json | ForEach-Object {
    Write-Summary "visual-studio: $($_.displayName) $($_.catalog.productDisplayVersion) at $($_.installationPath)"
    Get-ChildItem (Join-Path $_.installationPath 'VC\Tools\MSVC') -ErrorAction SilentlyContinue |
      ForEach-Object { Write-Summary "  msvc: $($_.Name)" }
  }
} else {
  Write-Summary 'visual-studio: vswhere not found'
}
$msvcp = Join-Path $env:WINDIR 'System32\msvcp140.dll'
if (Test-Path $msvcp) {
  Write-Summary "msvcp140 (System32): $((Get-Item $msvcp).VersionInfo.FileVersion)"
}
Invoke-Flutter --version 2>&1 | ForEach-Object { Write-Summary "flutter: $_" }

Push-Location $example
try {
  Invoke-Step 'pub-get' { Invoke-Flutter pub get }

  # 2. Builds ---------------------------------------------------------------
  if (-not $SkipBuild) {
    Invoke-Step 'build-debug' { Invoke-Flutter build windows --debug }
    Invoke-Step 'build-release' { Invoke-Flutter build windows --release }
  }

  # 3. Integration diagnostics ----------------------------------------------
  $defines = @(
    '--dart-define=RUN_WINDOWS_DIAGNOSTICS=true',
    "--dart-define=WINDOWS_DIAGNOSTIC_CYCLES=$Cycles"
  )
  Get-ChildItem 'integration_test\windows_*_diagnostic_test.dart' | Sort-Object Name | ForEach-Object {
    $file = "integration_test/$($_.Name)"
    Invoke-Step $_.BaseName { Invoke-Flutter test $file --device-id=windows @defines }
  }

  # 4. Application quit -----------------------------------------------------
  Invoke-Step 'build-app-quit' {
    Invoke-Flutter build windows --release --target=integration_test/windows_app_quit_diagnostic_app.dart
  }
  $exe = Get-ChildItem 'build\windows' -Recurse -Filter 'example.exe' -ErrorAction SilentlyContinue |
    Where-Object { $_.FullName -match '\\Release\\' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
  if (-not $exe) {
    $results.Add('FAIL  app-quit (release example.exe not found)')
  } elseif (-not ($Only.Count -gt 0 -and -not ($Only | Where-Object { 'app-quit' -like "*$_*" }))) {
    for ($i = 1; $i -le $QuitRuns; $i++) {
      $marker = Join-Path $OutDir "app-quit-$i.log"
      $env:FORGE_DIAG_OUT = $marker
      $p = Start-Process -FilePath $exe.FullName -PassThru
      if (-not $p.WaitForExit(90000)) {
        $p.Kill()
        $results.Add("FAIL  app-quit run $i (no exit after 90 s, log $(Split-Path -Leaf $marker))")
        continue
      }
      $code = $p.ExitCode
      $hex = '0x{0:X8}' -f $code
      $loaded = if (Test-Path $marker) { (Select-String -Path $marker -Pattern '^loaded').Count } else { 0 }
      $status = if ($code -eq 0 -and $loaded -eq 4) { 'PASS' } else { 'FAIL' }
      $results.Add("$status  app-quit run $i (exit $hex, loaded $loaded/4)")
    }
    Remove-Item Env:FORGE_DIAG_OUT -ErrorAction SilentlyContinue
  }
} finally {
  Pop-Location
}

# 5. Crash events ------------------------------------------------------------
$events = Get-WinEvent -FilterHashtable @{ LogName = 'Application'; StartTime = $started } -ErrorAction SilentlyContinue |
  Where-Object { $_.ProviderName -in @('Application Error', 'Windows Error Reporting', 'Application Hang') }
$eventLog = Join-Path $OutDir 'crash-events.log'
$events | Format-List TimeCreated, ProviderName, Id, Message | Out-File $eventLog
Write-Summary ''
Write-Summary "crash events since start: $(@($events).Count) (crash-events.log)"

Write-Summary ''
Write-Summary 'Results:'
$results | ForEach-Object { Write-Summary "  $_" }

Write-Summary ''
Write-Summary 'WINDOWS_DIAG lines:'
Get-ChildItem $OutDir -Filter '*.log' | ForEach-Object {
  Select-String -Path $_.FullName -Pattern 'WINDOWS_DIAG ' | ForEach-Object {
    Write-Summary ("  " + ($_.Line -replace '^.*?WINDOWS_DIAG ', ''))
  }
}
Write-Summary ''
Write-Summary "Output: $OutDir"
if ($results.Count -eq 0 -or ($results | Where-Object { $_ -like 'FAIL*' })) { exit 1 }
exit 0
