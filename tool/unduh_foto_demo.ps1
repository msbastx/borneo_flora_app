# Downloads the demo flora photos listed in blackbox_results\portal\demo_pilihan.json
# from kalimantanbio.com into blackbox_results\demo_foto\raw\<category>\.
$ErrorActionPreference = 'Continue'
Set-Location (Join-Path $PSScriptRoot '..')
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Log = 'blackbox_results\demo_foto\unduh_log.txt'
New-Item -ItemType Directory -Force -Path 'blackbox_results\demo_foto\raw' | Out-Null
"=== MULAI $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===" | Out-File $Log -Encoding utf8
$items = Get-Content 'blackbox_results\portal\demo_pilihan.json' -Raw -Encoding UTF8 | ConvertFrom-Json
foreach ($it in $items) {
  $dir = "blackbox_results\demo_foto\raw\$($it.cat)"
  New-Item -ItemType Directory -Force -Path $dir | Out-Null
  $ext = [IO.Path]::GetExtension(([Uri]$it.url).AbsolutePath)
  $dest = Join-Path $dir ($it.name + $ext)
  try { Invoke-WebRequest -Uri $it.url -OutFile $dest -TimeoutSec 60 -UseBasicParsing; "OK $dest" | Out-File $Log -Append -Encoding utf8 }
  catch { "GAGAL $($it.url) : $_" | Out-File $Log -Append -Encoding utf8 }
}
"=== SELESAI ===" | Out-File $Log -Append -Encoding utf8
