# Default mode verifies only. The explicit -Install switch never retries a failed install.
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$Apk,
  [string]$Serial,
  [string]$Sdk = $env:ANDROID_HOME,
  [switch]$Install
)
$ErrorActionPreference='Stop'
$project=Split-Path -Parent $PSScriptRoot
if (!$Sdk) { $Sdk=Join-Path $env:LOCALAPPDATA 'Android/Sdk' }
$adb=Join-Path $Sdk 'platform-tools/adb.exe'
$bt=Get-ChildItem -Directory (Join-Path $Sdk 'build-tools') |
  Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
  Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
if (!$bt) {throw 'Missing Android Build Tools.'}
$aapt=Join-Path $bt.FullName 'aapt.exe'
$signer=Join-Path $bt.FullName 'apksigner.bat'
if (!$env:JAVA_HOME -and (Test-Path 'C:/Program Files/Android/Android Studio/jbr')) {
  $env:JAVA_HOME='C:/Program Files/Android/Android Studio/jbr'
}
function Read-ViDuCertificate([string]$Path) {
  $out=& $signer verify --print-certs $Path
  if ($LASTEXITCODE -ne 0) {throw 'APK signature verification failed.'}
  $keys=@($out | Where-Object {$_ -match '^Signer #\d+ certificate SHA-256 digest: [a-fA-F0-9]{64}$'})
  if ($keys.Count -ne 1) {throw 'Unknown APK signer.'}
  return $keys[0]
}
$path=(Resolve-Path -LiteralPath $Apk).Path
$fingerprint=(Get-FileHash -LiteralPath $path).Hash
$meta=& $aapt dump badging $path
if ($LASTEXITCODE -ne 0 -or $meta[0] -notmatch "^package: name='com\.example\.vi_du' versionCode='(\d+)' versionName='([^']+)'") {throw 'Invalid package.'}
$code=[long]$Matches[1]
$name=$Matches[2]
$version=(Get-Content (Join-Path $project 'pubspec.yaml') -Raw)
if ($version -notmatch '(?m)^version:\s*([\d.]+)\+(\d+)\s*$') {throw 'Invalid pubspec version.'}
if ($code -ne [long]$Matches[2] -or $name -ne $Matches[1] -or $code -le 5006) {throw 'Stale APK. Rebuild from the current pubspec.'}
$connected=@(& $adb devices | ForEach-Object {if($_ -match '^(\S+)\s+device\s*$'){$Matches[1]}})
if (!$Serial -and $connected.Count -eq 1) {$Serial=$connected[0]}
if (!$Serial -or $Serial -notin $connected) {throw 'Select one authorized device using -Serial.'}
function Get-ViDuInstalledCode {
  $details=(& $adb -s $Serial shell dumpsys package com.example.vi_du) -join [Environment]::NewLine
  if ($LASTEXITCODE -ne 0 -or $details -notmatch '\bversionCode=(\d+)') {throw 'No verifiable installed app. Update cancelled.'}
  return [long]$Matches[1]
}
$current=Get-ViDuInstalledCode
if ($code -lt $current) {throw "Blocked downgrade: $current -> $code"}
$remote=(& $adb -s $Serial shell pm path com.example.vi_du | Where-Object {$_ -match '^package:.+/base\.apk$'} | Select-Object -First 1)
if (!$remote){throw 'Cannot verify installed APK.'}
$folder=Join-Path $project 'build/verified-apks'
New-Item -ItemType Directory -Force $folder | Out-Null
$before=Join-Path $folder ("installed-"+[guid]::NewGuid().ToString('N')+".apk")
& $adb -s $Serial pull $remote.Substring(8) $before
if ($LASTEXITCODE -ne 0) {throw 'Cannot verify installed signer.'}
if ((Read-ViDuCertificate $before) -ne (Read-ViDuCertificate $path)) {throw 'Signing certificate mismatch. Update blocked.'}
Write-Output "Verified com.example.vi_du on $Serial, installed=$current, candidate=$code, same signing certificate."
if (!$Install) {Write-Output 'Check only. Nothing installed.';return}
if ((Get-ViDuInstalledCode) -ne $current -or (Get-FileHash -LiteralPath $path).Hash -ne $fingerprint) {throw 'APK or device changed. Update cancelled.'}
& $adb -s $Serial install -r $path
if ($LASTEXITCODE -ne 0 -or (Get-ViDuInstalledCode) -ne $code) {throw 'Update failed. Stopped without removing data.'}
