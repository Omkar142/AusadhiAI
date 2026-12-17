# Owner-run end-to-end diagnostic: mint invite -> insert hash -> enroll ->
# analyze (synthetic text). Invite and token stay in memory only; the script
# prints ONLY HTTP statuses and the gateway error/success JSON (no secrets).
# Run from services\gateway:
#   powershell -ExecutionPolicy Bypass -File .\scripts\diag-analyze.ps1
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot/..
$base = 'https://ausadhiai.omkargochhayat.workers.dev'

$mintText = (node scripts/create-invite.mjs) -join "`n"
$invite = ([regex]'(?m)^\s*invite\s+(\S+)\s*$').Match($mintText).Groups[1].Value
$m = ([regex]"VALUES \('([0-9a-f]{64})',\s*(\d+),").Match($mintText)
if (-not $invite -or -not $m.Success) { throw 'mint parse failed' }

& npx wrangler d1 execute aushadhi-gateway --remote --json --command "INSERT INTO invites(hash, expires_at, used) VALUES ('$($m.Groups[1].Value)', $($m.Groups[2].Value), 0)" | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'invite insert failed' }
Write-Host 'invite inserted (hash only)'

$deviceId = 'owner-diag-' + [guid]::NewGuid().ToString().Substring(0, 8)
$enrollBody = @{ invite = $invite; device_id = $deviceId } | ConvertTo-Json
try {
  $tokResp = Invoke-RestMethod -Method Post -Uri "$base/v1/enroll" -ContentType 'application/json' -Body $enrollBody
} catch {
  "ENROLL_STATUS: $([int]$_.Exception.Response.StatusCode)"
  $_.ErrorDetails.Message
  exit 0
}
$tok = $tokResp.token
Write-Host 'ENROLL_OK (token received, not printed)'

$body = @{
  schema_version = '1.1'; request_id = [guid]::NewGuid().ToString()
  draft_revision = 0; evidence_snapshot_id = 'diag-1'; locale_hint = 'en'
  mode = 'synthetic'; text = 'Metformin 500 mg daily'
  media = @(); context = @(); consent_version = 'v1'
} | ConvertTo-Json
try {
  $r = Invoke-RestMethod -Method Post -Uri "$base/v1/analyze" -ContentType 'application/json' -Headers @{ Authorization = "Bearer $tok" } -Body $body
  'ANALYZE_OK'
  $r | ConvertTo-Json -Depth 6
} catch {
  "STATUS: $([int]$_.Exception.Response.StatusCode)"
  $_.ErrorDetails.Message
}
