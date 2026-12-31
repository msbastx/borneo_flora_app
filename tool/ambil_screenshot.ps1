# Captures documentation screenshots of KalimantanBio Mobile.
# Runs integration_test/screenshot_test.dart with flutter drive and saves an
# adb screencap whenever the test prints "SHOT|<name>" to logcat.
# Output: screenshots_aplikasi\<name>.png, log: screenshots_aplikasi\log.txt

$ErrorActionPreference = 'Continue'
Set-Location (Join-Path $PSScriptRoot '..')
$Pkg = 'com.kalimantanbio.mobile'
$Apk = 'build\app\outputs\flutter-apk\app-debug.apk'
$Out = 'screenshots_aplikasi'
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$Log = Join-Path $Out 'log.txt'
"=== MULAI $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===" | Out-File $Log -Encoding utf8

function Say($msg) { Write-Host $msg; $msg | Out-File $Log -Append -Encoding utf8 }

$doctor = & flutter doctor -v 2>&1 | Out-String
$m = [regex]::Match($doctor, 'Android SDK at (.+)')
if (-not $m.Success) { Say 'GAGAL: lokasi Android SDK tidak ditemukan'; exit 1 }
$Adb = Join-Path $m.Groups[1].Value.Trim() 'platform-tools\adb.exe'
Say "ADB=$Adb"

function AdbRun([string[]]$a) { & $Adb @a 2>&1 | Out-String }

# Pick the phone: Android 15 (API 35) when several are connected.
$Dev = $null
for ($i = 0; $i -lt 36 -and -not $Dev; $i++) {
  $ids = (AdbRun @('devices')) -split "`r?`n" | Where-Object { $_ -match '^(\S+)\s+device$' } | ForEach-Object { ($_ -split '\s+')[0] }
  foreach ($id in $ids) {
    $sdk = (AdbRun @('-s', $id, 'shell', 'getprop', 'ro.build.version.sdk')).Trim()
    if ($sdk -eq '35') { $Dev = $id }
  }
  if (-not $Dev) { Start-Sleep -Seconds 5 }
}
if (-not $Dev) { Say 'GAGAL: HP Android 15 tidak terdeteksi'; exit 1 }
$model = (AdbRun @('-s', $Dev, 'shell', 'getprop', 'ro.product.model')).Trim()
$rel = (AdbRun @('-s', $Dev, 'shell', 'getprop', 'ro.build.version.release')).Trim()
$size = (AdbRun @('-s', $Dev, 'shell', 'wm', 'size')).Trim()
Say "HP=$Dev model=$model android=$rel $size"

Say '[1/5] Build APK screenshot...'
Push-Location android; & .\gradlew.bat --stop 2>&1 | Out-File ..\$Log -Append -Encoding utf8; Pop-Location
if (Test-Path $Apk) { Remove-Item $Apk }
& flutter build apk --debug -t integration_test/screenshot_test.dart 2>&1 | Out-File $Log -Append -Encoding utf8
if (-not (Test-Path $Apk)) { Say 'GAGAL BUILD, lihat log.txt'; exit 1 }

Say '[2/5] Pasang APK dan salin foto uji...'
AdbRun @('-s', $Dev, 'uninstall', $Pkg) | Out-File $Log -Append -Encoding utf8
AdbRun @('-s', $Dev, 'install', $Apk) | Out-File $Log -Append -Encoding utf8
AdbRun @('-s', $Dev, 'shell', 'pm', 'grant', $Pkg, 'android.permission.CAMERA') | Out-File $Log -Append -Encoding utf8
foreach ($f in @('flora', 'endemik')) {
  AdbRun @('-s', $Dev, 'push', "blackbox_results\fixtures\$f.jpg", "/data/local/tmp/shot_$f.jpg") | Out-File $Log -Append -Encoding utf8
  AdbRun @('-s', $Dev, 'shell', 'chmod', '644', "/data/local/tmp/shot_$f.jpg") | Out-Null
}
AdbRun @('-s', $Dev, 'shell', 'run-as', $Pkg, 'mkdir', '-p', 'app_flutter/blackbox') | Out-File $Log -Append -Encoding utf8
foreach ($f in @('flora', 'endemik')) {
  AdbRun @('-s', $Dev, 'shell', "run-as $Pkg sh -c 'cat > app_flutter/blackbox/$f.jpg' < /data/local/tmp/shot_$f.jpg") | Out-File $Log -Append -Encoding utf8
}

Say '[3/5] Merapikan status bar (demo mode)...'
AdbRun @('-s', $Dev, 'shell', 'settings', 'put', 'global', 'sysui_demo_allowed', '1') | Out-Null
foreach ($c in @(
    'command enter',
    'command clock -e hhmm 0900',
    'command battery -e level 100 -e plugged false',
    'command network -e wifi show -e level 4',
    'command notifications -e visible false')) {
  AdbRun @('-s', $Dev, 'shell', "am broadcast -a com.android.systemui.demo -e $c") | Out-Null
}

Say '[4/5] Menjalankan aplikasi dan mengambil screenshot (5-10 menit, jangan sentuh HP)...'
AdbRun @('-s', $Dev, 'logcat', '-c') | Out-Null
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $Adb
$psi.Arguments = "-s $Dev logcat -v raw -s flutter:I"
$psi.RedirectStandardOutput = $true
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$cat = [System.Diagnostics.Process]::Start($psi)

$driveLog = Join-Path $Out 'flutter_drive.txt'
$drive = Start-Process -FilePath 'cmd.exe' -NoNewWindow -PassThru -RedirectStandardOutput $driveLog -RedirectStandardError (Join-Path $Out 'flutter_drive_err.txt') `
  -ArgumentList "/c flutter drive --driver=test_driver/integration_test.dart --target=integration_test/screenshot_test.dart --use-application-binary $Apk -d $Dev"

$count = 0
$reader = $cat.StandardOutput
$task = $reader.ReadLineAsync()
$deadline = (Get-Date).AddMinutes(25)
while ((Get-Date) -lt $deadline) {
  if (-not $task.Wait(500)) {
    if ($drive.HasExited) { break }
    continue
  }
  $line = $task.Result
  if ($null -eq $line) { break }
  $task = $reader.ReadLineAsync()
  if ($line -match 'SHOT\|([A-Za-z0-9_\-]+)') {
    $name = $Matches[1]
    AdbRun @('-s', $Dev, 'shell', 'screencap', '-p', '/sdcard/kb_shot.png') | Out-Null
    AdbRun @('-s', $Dev, 'pull', '/sdcard/kb_shot.png', (Join-Path $Out "$name.png")) | Out-Null
    $count++
    Say "  foto $count : $name"
  } elseif ($line -match 'ADB\|airplane_on') {
    AdbRun @('-s', $Dev, 'shell', 'cmd', 'connectivity', 'airplane-mode', 'enable') | Out-File $Log -Append -Encoding utf8
    Say '  mode pesawat ON'
  } elseif ($line -match 'ADB\|airplane_off') {
    AdbRun @('-s', $Dev, 'shell', 'cmd', 'connectivity', 'airplane-mode', 'disable') | Out-File $Log -Append -Encoding utf8
    Say '  mode pesawat OFF'
  } elseif ($line -match 'SHOTS_DONE') {
    Say '  tes selesai'
  } elseif ($line -match 'EXCEPTION|Test failed|TestFailure|Not shown within|Still shown after') {
    Say "  ! $line"
  }
}
$drive.WaitForExit(120000) | Out-Null
if (-not $cat.HasExited) { $cat.Kill() }

Say '[5/5] Membereskan HP...'
AdbRun @('-s', $Dev, 'shell', 'cmd', 'connectivity', 'airplane-mode', 'disable') | Out-Null
AdbRun @('-s', $Dev, 'shell', 'am broadcast -a com.android.systemui.demo -e command exit') | Out-Null
AdbRun @('-s', $Dev, 'shell', 'rm', '-f', '/sdcard/kb_shot.png', '/data/local/tmp/shot_flora.jpg', '/data/local/tmp/shot_endemik.jpg') | Out-Null
# Remove the test build so its offline report queue can never be sent.
AdbRun @('-s', $Dev, 'uninstall', $Pkg) | Out-File $Log -Append -Encoding utf8
Get-Content $driveLog -ErrorAction SilentlyContinue | Out-File $Log -Append -Encoding utf8
Say "=== SELESAI $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $count screenshot di folder $Out ==="
