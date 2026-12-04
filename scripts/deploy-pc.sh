#!/usr/bin/env bash
# Mirror the addon (and the probe) from this checkout onto the test PC over ssh, replacing what is there.
# Usage: scripts/deploy-pc.sh [host]   (default host: ttik3rathome, the Windows test rig on tailscale; its ssh shell is PowerShell)
# In game: /reload picks up Lua changes; a new file, TOC or texture path needs a client restart.
set -euo pipefail
host=${1:-ttik3rathome}
root=$(cd "$(dirname "$0")/.." && pwd)
tarball=$(mktemp "${TMPDIR:-/tmp}/ahl-deploy.XXXXXX") # template form: BSD (macOS) mktemp has no --suffix
trap 'rm -f "$tarball"' EXIT
tar -C "$root" -cf "$tarball" ForeverAuctionatorLedger AHLedgerProbe
scp -q "$tarball" "$host:ahl-deploy.tar"

read -r -d '' ps1 <<'PS' || true
$ErrorActionPreference = "Stop"
$addons = "G:\Battlenet\World of Warcraft\_forever_\Interface\AddOns"
$tar = Join-Path $HOME "ahl-deploy.tar"
$tmp = Join-Path $env:TEMP "ahl-deploy"
if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
New-Item -ItemType Directory $tmp | Out-Null
tar -xf $tar -C $tmp
foreach ($d in "ForeverAuctionatorLedger", "AHLedgerProbe") {
  robocopy (Join-Path $tmp $d) (Join-Path $addons $d) /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "robocopy failed for $d ($LASTEXITCODE)" }
}
Remove-Item -Recurse -Force $tmp
Remove-Item -Force $tar
PS
out=$(ssh "$host" "powershell -NoProfile -EncodedCommand $(printf '%s' "$ps1" | iconv -t UTF-16LE | base64 -w0)" 2>&1) || { printf '%s\n' "$out" | grep -v -e '^#< CLIXML'; exit 1; }
echo "deployed $(git -C "$root" rev-parse --short HEAD) to $host"
