# Builds the release APK and installs it on the phone with the given API level.
# Default -Sdk 34 (Android 14, OPPO A77s). Use -Sdk 35 for the Android 15 phone.
param([string]$Sdk = '34')
# Log: blackbox_results\pasang_rilis_log.txt
$ErrorActionPreference = 'Continue'
Set-Location (Join-Path $PSScriptRoot '..')
$Pkg = 'com.kalimantanbio.mobile'
$Log = 'blackbox_results\pasang_rilis_log.txt'
"=== MULAI $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===" | Out-File $Log -Encoding utf8
function Say($msg) { Write-Host $msg; $msg | Out-File $Log -Append -Encoding utf8 }

$doctor = & flutter doctor -v 2>&1 | Out-String
$m = [regex]::Match($doctor, 'Android SDK at (.+)')
if (-not $m.Success) { Say 'GAGAL: lokasi Android SDK tidak ditemukan'; exit 1 }
$Adb = Join-Path $m.Groups[1].Value.Trim() 'platform-tools\adb.exe'
function AdbRun([string[]]$a) { & $Adb @a 2>&1 | Out-String }

$Dev = $null
for ($i = 0; $i -lt 36 -and -not $Dev; $i++) {
  $ids = (AdbRun @('devices')) -split "`r?`n" | Where-Object { $_ -match '^(\S+)\s+device$' } | ForEach-Object { ($_ -split '\s+')[0] }
  foreach ($id in $ids) {
    if ((AdbRun @('-s', $id, 'shell', 'getprop', 'ro.build.version.sdk')).Trim() -eq $Sdk) { $Dev = $id }
  }
  if (-not $Dev) { Start-Sleep -Seconds 5 }
}
if (-not $Dev) { Say "GAGAL: HP dengan API $Sdk tidak terdeteksi"; exit 1 }
Say "HP=$Dev model=$((AdbRun @('-s', $Dev, 'shell', 'getprop', 'ro.product.model')).Trim())"

$abi = (AdbRun @('-s', $Dev, 'shell', 'getprop', 'ro.product.cpu.abi')).Trim()
$Apk = "build\app\outputs\flutter-apk\app-$abi-release.apk"
Say "[1/2] Build APK rilis untuk $abi ..."
Push-Location android; & .\gradlew.bat --stop 2>&1 | Out-Null; Pop-Location
& flutter build apk --release --split-per-abi 2>&1 | Out-File $Log -Append -Encoding utf8
if (-not (Test-Path $Apk)) { Say "GAGAL BUILD: $Apk tidak ada, lihat log"; exit 1 }

Say '[2/2] Pasang ke HP...'
$out = AdbRun @('-s', $Dev, 'install', '-r', $Apk)
$out | Out-File $Log -Append -Encoding utf8
if ($out -match 'INSTALL_FAILED_UPDATE_INCOMPATIBLE|signatures do not match') {
  Say '  Versi lama memakai tanda tangan berbeda, dicopot dulu lalu dipasang ulang.'
  AdbRun @('-s', $Dev, 'uninstall', $Pkg) | Out-File $Log -Append -Encoding utf8
  $out = AdbRun @('-s', $Dev, 'install', $Apk)
  $out | Out-File $Log -Append -Encoding utf8
}
if ($out -match 'Success') { Say "=== BERHASIL: $Apk terpasang di HP ===" } else { Say '=== GAGAL PASANG, lihat log ===' }
