#!/usr/bin/env bash
# Mirror the addon (and the probe) from this checkout onto the test PC over ssh, replacing what is there.
# Usage: scripts/deploy-pc.sh [host]   (default host: ttik3rathome, the Windows test rig on tailscale; its ssh shell is PowerShell)
# In game: /reload picks up Lua changes; a new file, TOC or texture path needs a client restart.
# One deploy at a time from this machine, whichever checkout runs it: a second run waits for the first (two runs
# would share the PC's ahl-deploy.tar and temp folder and mirror over each other). A lock left by a dead run is cleared.
set -euo pipefail
host=${1:-ttik3rathome}
root=$(cd "$(dirname "$0")/.." && pwd)
lock=/tmp/fal-deploy-pc.lock
tries=0
until mkdir "$lock" 2>/dev/null; do
  owner=$(cat "$lock/pid" 2>/dev/null || true)
  if [ -n "$owner" ] && ! kill -0 "$owner" 2>/dev/null; then rm -rf "$lock"; continue; fi
  [ "$tries" -eq 0 ] && echo "waiting for the deploy running as pid ${owner:-?}..." >&2
  tries=$((tries + 1))
  [ "$tries" -lt 300 ] || { echo "error: $lock still held after 10 minutes" >&2; exit 1; }
  sleep 2
done
echo $$ > "$lock/pid"
tarball=""
trap 'rm -rf "$lock"; [ -z "$tarball" ] || rm -f "$tarball"' EXIT
trap 'exit 1' INT TERM HUP
tarball=$(mktemp "${TMPDIR:-/tmp}/fal-deploy.XXXXXX") # template form: BSD (macOS) mktemp has no --suffix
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
