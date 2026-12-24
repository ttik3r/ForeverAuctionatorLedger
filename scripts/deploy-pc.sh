#!/usr/bin/env bash
# Mirror the addon, the old-saves stub folder (ForeverAuctionatorLedger) and the probe from this checkout onto a Windows test PC over ssh, replacing what is there. # rename-agb: keep
# Usage: scripts/deploy-pc.sh [host]
# The PC's ssh shell must be PowerShell. Settings come from the environment, else from .agb_local/pc.env (shell
# syntax, git-ignored) in the main checkout, which its worktrees share; scripts/fetch-saves.sh reads the same file:
#   AGB_PC_HOST   ssh host of the PC (the host argument overrides it)
#   AGB_PC_WOW    the game folder on the PC, forward slashes, e.g. C:/Program Files/World of Warcraft/_classic_era_
# In game: /reload picks up Lua changes; a new file, TOC or texture path needs a client restart.
# One deploy at a time from this machine, whichever checkout runs it: a second run waits for the first (two runs
# would share the PC's ahl-deploy.tar and temp folder and mirror over each other). A lock left by a dead run is cleared.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
common=$(git -C "$root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)
cfg=${common:+$(dirname "$common")/.agb_local/pc.env}
# the environment wins over the file
env_host=${AGB_PC_HOST:-} env_wow=${AGB_PC_WOW:-}
if [[ -n $cfg && -f $cfg ]]; then . "$cfg"; fi
host=${1:-${env_host:-${AGB_PC_HOST:-}}}
wow=${env_wow:-${AGB_PC_WOW:-}}
wow=${wow%/}
[[ -n $host && -n $wow ]] || { echo "set AGB_PC_HOST and AGB_PC_WOW (environment or ${cfg:-.agb_local/pc.env})" >&2; exit 2; }
lock=/tmp/agb-deploy-pc.lock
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
tarball=$(mktemp "${TMPDIR:-/tmp}/agb-deploy.XXXXXX") # template form: BSD (macOS) mktemp has no --suffix
tar -C "$root" -cf "$tarball" AuctionatorGoblin ForeverAuctionatorLedger AGBProbe # rename-agb: keep
scp -q "$tarball" "$host:ahl-deploy.tar"

# the AddOns folder as a PowerShell single-quoted string: backslashes, ' doubled
addons=$(printf '%s/Interface/AddOns' "$wow" | tr / '\\' | sed "s/'/''/g")
read -r -d '' ps1 <<'PS' || true
$ErrorActionPreference = "Stop"
$tar = Join-Path $HOME "ahl-deploy.tar"
$tmp = Join-Path $env:TEMP "ahl-deploy"
if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
New-Item -ItemType Directory $tmp | Out-Null
tar -xf $tar -C $tmp
# ForeverAuctionatorLedger is the stub that carries the old saves (AGB-709): /MIR leaves only its .toc and Bindings.xml, so the # rename-agb: keep
# old full addon (Source, Media) never loads beside the new one.
foreach ($d in "AuctionatorGoblin", "ForeverAuctionatorLedger", "AGBProbe") { # rename-agb: keep
  robocopy (Join-Path $tmp $d) (Join-Path $addons $d) /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "robocopy failed for $d ($LASTEXITCODE)" }
}
# The probe folder from before the rename to AGB (AGB-709) goes too.
$oldp = Join-Path $addons "FALProbe"; if (Test-Path $oldp) { Remove-Item -Recurse -Force $oldp } # rename-agb: keep
# The probe folder from before the rename (AGB-571) goes: with AGBProbe next to it both would load.
$old = Join-Path $addons "AHLedgerProbe"; if (Test-Path $old) { Remove-Item -Recurse -Force $old } # AGB-571
Remove-Item -Recurse -Force $tmp
Remove-Item -Force $tar
PS
ps1="\$addons = '$addons'"$'\n'"$ps1"
out=$(ssh "$host" "powershell -NoProfile -EncodedCommand $(printf '%s' "$ps1" | iconv -t UTF-16LE | base64 | tr -d '\n')" 2>&1) || { printf '%s\n' "$out" | grep -v -e '^#< CLIXML'; exit 1; }
echo "deployed $(git -C "$root" rev-parse --short HEAD) to $host"
