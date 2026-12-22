# Measures release APK sizes of iteration 1 and iteration 2 with the same build types,
# so both iterations can be compared fairly (universal vs universal, arm64 vs arm64).
param(
  [string]$Iter1 = (Join-Path (Split-Path $PSScriptRoot -Parent) '..\borneo_flora_iter1'),
  [string]$Iter2 = (Split-Path $PSScriptRoot -Parent)
)
$ErrorActionPreference = 'Continue'
$Out = Join-Path $Iter2 'blackbox_results\ukuran_apk.txt'
"=== Ukuran APK rilis per iterasi, $(Get-Date -Format 'dd/MM/yyyy HH:mm') ===" | Out-File $Out -Encoding utf8

function Size-Line($label, $file) {
  if (Test-Path $file) {
    $b = (Get-Item $file).Length
    $mb = [math]::Round($b / 1000000, 2)
    "$label`t$b byte`t$mb MB" | Tee-Object -FilePath $Out -Append
  } else {
    "$label`tTIDAK ADA ($file)" | Tee-Object -FilePath $Out -Append
  }
}

foreach ($it in @(@('Iterasi 1', $Iter1), @('Iterasi 2', $Iter2))) {
  $label = $it[0]; $dir = (Resolve-Path $it[1] -ErrorAction SilentlyContinue)
  if (-not $dir) { "$label`tfolder tidak ditemukan: $($it[1])" | Tee-Object -FilePath $Out -Append; continue }
  Write-Host "`n[$label] $dir" -ForegroundColor Cyan
  Push-Location $dir
  $commit = (git --no-optional-locks rev-parse --short HEAD) 2>$null
  "`n[$label] folder $dir, commit $commit" | Tee-Object -FilePath $Out -Append
  flutter pub get | Out-Null
  $apk = Join-Path $dir 'build\app\outputs\flutter-apk'

  Write-Host "  build universal ..." -ForegroundColor Yellow
  flutter build apk --release 2>&1 | Select-Object -Last 3
  Size-Line "$label universal (3 prosesor)" (Join-Path $apk 'app-release.apk')

  Write-Host "  build per prosesor ..." -ForegroundColor Yellow
  flutter build apk --release --split-per-abi 2>&1 | Select-Object -Last 5
  foreach ($abi in 'arm64-v8a', 'armeabi-v7a', 'x86_64') {
    Size-Line "$label $abi" (Join-Path $apk "app-$abi-release.apk")
  }
  Size-Line "$label model .ptl" (Join-Path $dir 'assets\model_flora.ptl')
  Pop-Location
}
"`n=== SELESAI ===" | Tee-Object -FilePath $Out -Append
Write-Host "`nHasil tersimpan di $Out" -ForegroundColor Green
