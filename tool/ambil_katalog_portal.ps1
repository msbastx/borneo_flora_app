# Reads the public species catalog of kalimantanbio.com (GET only) and saves:
#   blackbox_results\portal\katalog_plantae.json  (all Plantae species, list API)
#   blackbox_results\portal\lookup_ai_key.json   (species/lookup/?ai_key=0..74)
$ErrorActionPreference = 'Continue'
Set-Location (Join-Path $PSScriptRoot '..')
$Base = 'https://kalimantanbio.com/api/v1'
$Out = 'blackbox_results\portal'
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$Log = Join-Path $Out 'log.txt'
"=== MULAI $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===" | Out-File $Log -Encoding utf8
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$all = @()
$url = "$Base/species/?kingdom=Plantae&page_size=100"
while ($url) {
  try { $page = Invoke-RestMethod -Uri $url -TimeoutSec 30 } catch { "GAGAL list $url : $_" | Out-File $Log -Append; break }
  $all += $page.results
  $url = $page.next
}
$all | ConvertTo-Json -Depth 6 | Out-File (Join-Path $Out 'katalog_plantae.json') -Encoding utf8
"list: $($all.Count) spesies Plantae" | Out-File $Log -Append

$rows = @()
for ($k = 0; $k -lt 75; $k++) {
  try {
    $r = Invoke-RestMethod -Uri "$Base/species/lookup/?ai_key=$k" -TimeoutSec 30
    $rows += [pscustomobject]@{ ai_key = $k; found = $true; data = $r }
  } catch {
    $code = $null; try { $code = $_.Exception.Response.StatusCode.value__ } catch {}
    $rows += [pscustomobject]@{ ai_key = $k; found = $false; status = $code }
  }
}
$rows | ConvertTo-Json -Depth 8 | Out-File (Join-Path $Out 'lookup_ai_key.json') -Encoding utf8
"lookup: $(@($rows | Where-Object { $_.found }).Count) dari 75 ditemukan" | Out-File $Log -Append
"=== SELESAI $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') ===" | Out-File $Log -Append
