# Copies blackbox_results\demo_foto\<1..4 category> to every connected phone,
# into Pictures/KalimantanBio Demo/, and asks Android to index them so they
# show up in the gallery picker. Log: blackbox_results\demo_foto\kirim_log.txt
$ErrorActionPreference = 'Continue'
Set-Location (Join-Path $PSScriptRoot '..')
$Log = 'blackbox_results\demo_foto\kirim_log.txt'
"=== MULAI $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===" | Out-File $Log -Encoding utf8
function Say($msg) { Write-Host $msg; $msg | Out-File $Log -Append -Encoding utf8 }
$doctor = & flutter doctor -v 2>&1 | Out-String
$m = [regex]::Match($doctor, 'Android SDK at (.+)')
$Adb = Join-Path $m.Groups[1].Value.Trim() 'platform-tools\adb.exe'
function AdbRun([string[]]$a) { & $Adb @a 2>&1 | Out-String }
$ids = (AdbRun @('devices')) -split "`r?`n" | Where-Object { $_ -match '^(\S+)\s+device$' } | ForEach-Object { ($_ -split '\s+')[0] }
if (-not $ids) { Say 'GAGAL: tidak ada HP tersambung'; exit 1 }
$Remote = '/sdcard/Pictures/KalimantanBio Demo'
foreach ($dev in $ids) {
  $model = (AdbRun @('-s', $dev, 'shell', 'getprop', 'ro.product.model')).Trim()
  Say "HP $dev ($model)"
  foreach ($cat in Get-ChildItem 'blackbox_results\demo_foto' -Directory | Where-Object { $_.Name -match '^[1-4]_' }) {
    AdbRun @('-s', $dev, 'shell', 'mkdir', '-p', "`"$Remote/$($cat.Name)`"") | Out-Null
    foreach ($f in Get-ChildItem $cat.FullName -File) {
      $out = AdbRun @('-s', $dev, 'push', $f.FullName, "$Remote/$($cat.Name)/$($f.Name)")
      if ($out -match 'pushed') { Say "  OK $($cat.Name)/$($f.Name)" } else { Say "  GAGAL $($cat.Name)/$($f.Name): $out" }
    }
  }
  AdbRun @('-s', $dev, 'shell', 'content', 'call', '--method', 'scan_volume', '--uri', 'content://media', '--arg', 'external_primary') | Out-File $Log -Append -Encoding utf8
}
Say '=== SELESAI ==='
