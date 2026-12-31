# Runs integration_test/tm03_test.dart on the Android 15 phone for iteration 1 (worktree)
# and iteration 2 (this repo), using the demo photos in blackbox_results\demo_foto.
# Afterwards the iteration 2 release APK is installed again for the live demo.
param(
  [string]$Sdk = '35',
  [string]$Hanya = '',
  [string]$Iter1 = (Join-Path (Split-Path $PSScriptRoot -Parent) '..\borneo_flora_iter1')
)
$ErrorActionPreference = 'Continue'
$Repo = Split-Path $PSScriptRoot -Parent
# Iteration 2 uses the new application ID; the iteration 1 commit still uses the old one.
$PkgIter2 = 'com.kalimantanbio.mobile'
$PkgIter1 = 'biodiversitas.florneo'
$Pkg = $PkgIter2
$RanIter1 = $false
$Out = Join-Path $Repo 'blackbox_results\tm03_foto_demo.txt'
$Log = Join-Path $Repo 'blackbox_results\tm03_foto_demo_log.txt'
"=== MULAI $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===" | Out-File $Log -Encoding utf8
"=== Skor TM-03 foto demo, $(Get-Date -Format 'dd/MM/yyyy HH:mm') ===" | Out-File $Out -Encoding utf8 -Append:([bool]$Hanya)
function Say($msg) { Write-Host $msg; $msg | Out-File $Log -Append -Encoding utf8 }

$doctor = & flutter doctor -v 2>&1 | Out-String
$m = [regex]::Match($doctor, 'Android SDK at (.+)')
if (-not $m.Success) { Say 'GAGAL: lokasi Android SDK tidak ditemukan'; exit 1 }
$Adb = Join-Path $m.Groups[1].Value.Trim() 'platform-tools\adb.exe'
function AdbRun([string[]]$a) { & $Adb @a 2>&1 | Out-String }

$Dev = $null
for ($i = 0; $i -lt 36 -and -not $Dev; $i++) {
  $ids = (AdbRun @('devices')) -split "`r?`n" | Where-Object { $_ -match '^(\S+)\s+device$' } | ForEach-Object { ($_ -split '\s+')[0] }
  foreach ($id in $ids) { if ((AdbRun @('-s', $id, 'shell', 'getprop', 'ro.build.version.sdk')).Trim() -eq $Sdk) { $Dev = $id } }
  if (-not $Dev) { Start-Sleep -Seconds 5 }
}
if (-not $Dev) { Say "GAGAL: HP dengan API $Sdk tidak terdeteksi"; exit 1 }
Say "HP=$Dev model=$((AdbRun @('-s', $Dev, 'shell', 'getprop', 'ro.product.model')).Trim())"

$Photos = Get-ChildItem (Join-Path $Repo 'blackbox_results\demo_foto') -Directory |
  Where-Object { $_.Name -match '^\d_' } |
  ForEach-Object { Get-ChildItem $_.FullName -File -Include *.jpg, *.jpeg, *.png -Recurse }
Say "Foto demo: $($Photos.Count)"

foreach ($it in @(@('Iterasi 1', $Iter1), @('Iterasi 2', $Repo))) {
  if ($Hanya -and $it[0] -ne "Iterasi $Hanya") { continue }
  $label = $it[0]; $dir = Resolve-Path $it[1] -ErrorAction SilentlyContinue
  if (-not $dir) { Say "$label dilewati: folder $($it[1]) tidak ada"; continue }
  Say "`n[$label] $dir"
  Push-Location $dir
  $Pkg = if ($dir.Path -ne $Repo) { $PkgIter1 } else { $PkgIter2 }
  if ($dir.Path -ne $Repo) {
    $RanIter1 = $true
    # The iteration 2 package was renamed to kalimantanbio_mobile; the iteration 1
    # commit still uses the old package name untitled.
    (Get-Content (Join-Path $Repo 'integration_test\tm03_test.dart') -Raw) -replace 'package:kalimantanbio_mobile/', 'package:untitled/' |
      Set-Content 'integration_test\tm03_test.dart' -Encoding utf8
    # At commit a29047c the Kotlin package of MainActivity (com.example.untitled) does not match the
    # Android namespace (biodiversitas.florneo), so the app closes right after launch. Fix it in this
    # disposable worktree only; it does not touch the model or inference code.
    $ma = 'android\app\src\main\kotlin\com\example\untitled\MainActivity.kt'
    if (Test-Path $ma) {
      (Get-Content $ma -Raw) -replace 'package com\.example\.untitled', "package $PkgIter1" | Set-Content $ma -Encoding utf8
      Say "  MainActivity disesuaikan ke paket $PkgIter1 (hanya di salinan iterasi 1)"
    }
  }
  if (Test-Path 'android\gradlew.bat') { Push-Location android; & .\gradlew.bat --stop 2>&1 | Out-Null; Pop-Location }
  Say '  build APK debug untuk tes ...'
  & flutter pub get 2>&1 | Out-File $Log -Append -Encoding utf8
  & flutter build apk --debug -t integration_test/tm03_test.dart 2>&1 | Out-File $Log -Append -Encoding utf8
  $Apk = 'build\app\outputs\flutter-apk\app-debug.apk'
  if (-not (Test-Path $Apk)) { Say "  GAGAL BUILD, lihat log"; Pop-Location; continue }

  Say '  pasang APK dan salin foto ...'
  AdbRun @('-s', $Dev, 'uninstall', $Pkg) | Out-File $Log -Append -Encoding utf8
  AdbRun @('-s', $Dev, 'install', $Apk) | Out-File $Log -Append -Encoding utf8
  foreach ($f in $Photos) {
    $group = $f.Directory.Name
    AdbRun @('-s', $Dev, 'push', $f.FullName, '/data/local/tmp/tm03.jpg') | Out-Null
    AdbRun @('-s', $Dev, 'shell', 'chmod', '644', '/data/local/tmp/tm03.jpg') | Out-Null
    AdbRun @('-s', $Dev, 'shell', "run-as $Pkg mkdir -p app_flutter/tm03/$group") | Out-Null
    AdbRun @('-s', $Dev, 'shell', "run-as $Pkg sh -c 'cat > app_flutter/tm03/$group/$($f.Name)' < /data/local/tmp/tm03.jpg") | Out-Null
  }
  AdbRun @('-s', $Dev, 'shell', "run-as $Pkg ls -R app_flutter/tm03") | Out-File $Log -Append -Encoding utf8

  Say '  menjalankan tes di HP (jangan sentuh HP) ...'
  & flutter drive --driver=test_driver/integration_test.dart --target=integration_test/tm03_test.dart --use-application-binary $Apk -d $Dev 2>&1 |
    ForEach-Object { "$_" } | Tee-Object -Variable driveLines | Where-Object { $_ -match 'TM03|flutter \(|Error|error|Exception|VMService|Installing|Launching|Waiting' } | Out-Host
  $drive = $driveLines | Out-String
  $drive | Out-File $Log -Append -Encoding utf8
  "`n[$label]" | Out-File $Out -Append -Encoding utf8
  $lines = [regex]::Matches($drive, 'TM03(META)?\|[^\r\n]+') | ForEach-Object { $_.Value }
  if ($lines.Count -eq 0) { Say "  tidak ada hasil TM03, lihat log" } else { $lines | Out-File $Out -Append -Encoding utf8; Say "  $($lines.Count) baris hasil" }
  Pop-Location
}

Say "`nMemasang ulang APK rilis iterasi 2 untuk demo ..."
$abi = (AdbRun @('-s', $Dev, 'shell', 'getprop', 'ro.product.cpu.abi')).Trim()
$Rel = Join-Path $Repo "build\app\outputs\flutter-apk\app-$abi-release.apk"
$Pkg = $PkgIter2
# Remove the iteration 1 test build so only one KalimantanBio Mobile stays on the phone.
if ($RanIter1) { AdbRun @('-s', $Dev, 'uninstall', $PkgIter1) | Out-File $Log -Append -Encoding utf8 }
AdbRun @('-s', $Dev, 'uninstall', $Pkg) | Out-File $Log -Append -Encoding utf8
if (Test-Path $Rel) { $r = AdbRun @('-s', $Dev, 'install', $Rel); $r | Out-File $Log -Append -Encoding utf8; Say "  pasang rilis: $(if ($r -match 'Success') {'BERHASIL'} else {'GAGAL, jalankan pasang_rilis_hp_utama.bat'})" }
else { Say '  APK rilis tidak ada, jalankan pasang_rilis_hp_utama.bat' }
"`n=== SELESAI ===" | Out-File $Out -Append -Encoding utf8
Say "Hasil: $Out"
