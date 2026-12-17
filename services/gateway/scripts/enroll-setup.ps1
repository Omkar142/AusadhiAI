# Owner-run enrollment setup: mint a one-time invite, insert ONLY its
# SHA-256 hash into the remote D1 invites table, then verify the row.
# Prints the invite once for pasting into the app. Never paste the invite
# into chat, git, or screenshots. Run from services\gateway:
#   powershell -ExecutionPolicy Bypass -File .\scripts\enroll-setup.ps1
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot/..

$mintOut = node scripts/create-invite.mjs
if ($LASTEXITCODE -ne 0) { throw 'mint failed (see output above)' }
$mintText = $mintOut -join "`n"
$invite = ([regex]'(?m)^\s*invite\s+(\S+)\s*$').Match($mintText).Groups[1].Value
$m = ([regex]"VALUES \('([0-9a-f]{64})',\s*(\d+),").Match($mintText)
if (-not $invite -or -not $m.Success) {
  throw "parse failed. Output was: $mintText"
}
$hash = $m.Groups[1].Value
$exp = $m.Groups[2].Value
Write-Host "Inserting invite hash $($hash.Substring(0, 8))... (the invite itself never leaves this machine)"

$insertOut = npx wrangler d1 execute aushadhi-gateway --remote --json --command "INSERT INTO invites(hash, expires_at, used) VALUES ('$hash', $exp, 0)"
if ($LASTEXITCODE -ne 0) { throw "INSERT failed (see below)`n$insertOut" }
Write-Host $insertOut

$checkOut = npx wrangler d1 execute aushadhi-gateway --remote --json --command "SELECT count(*) AS n FROM invites WHERE hash = '$hash' AND used = 0"
if ($LASTEXITCODE -ne 0) { throw "verify query failed (see below)`n$checkOut" }
$n = (($checkOut | ConvertFrom-Json)[0].results[0].n)
if ([int]$n -lt 1) { throw "verify failed: row not found after insert. Last output:`n$checkOut" }

Write-Host ''
Write-Host 'SETUP_OK'
Write-Host 'Paste this invite into the app only (Family > gear > Connected AI > tick consent > Connect):'
Write-Host $invite
Write-Host 'In chat, reply only: SETUP_OK'
