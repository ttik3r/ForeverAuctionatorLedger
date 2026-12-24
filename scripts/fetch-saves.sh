#!/usr/bin/env bash
# Copy your add-on SavedVariables from the test PC into a dated folder on this machine, so the playground and the
# headless UI run can use your real data instead of the generated data (playground/README.md, "Real data").
#   scripts/fetch-saves.sh          fetch a snapshot (read-only on the PC), then link it into the playground
#                                    when playground/data/real does not exist yet
#   scripts/fetch-saves.sh --link   only (re)point playground/data/real at <dest>/latest, no fetch
# The saves are personal data (character names, realm, gold, account id): they stay out of git in
# <dest>/<date>/ (mode 600), with <dest>/latest pointing at the newest one, and playground/data/real is git-ignored.
# Settings come from the environment, else from .agb_local/pc.env (shell syntax, git-ignored) in the main checkout,
# which its worktrees share; scripts/deploy-pc.sh reads the same file:
#   AGB_PC_HOST       ssh host of the PC (required; its ssh shell must be PowerShell)
#   AGB_PC_WOW        the game folder on the PC, forward slashes (required), e.g.
#                     C:/Program Files/World of Warcraft/_classic_era_
#   AGB_PC_ACCOUNT    the account folder under WTF/Account (default: the one account folder that has this add-on's
#                     save; set it when there are several)
#   AGB_SAVES_DEST    where snapshots go (default .agb_local/saves in the main checkout)
#   AGB_FETCH_ANYWAY  1 = fetch while the game is running (the files are then only as new as the last logout/reload)
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
common=$(git -C "$root" rev-parse --path-format=absolute --git-common-dir) || { echo "run this from a git checkout of the repo" >&2; exit 1; }
local_dir="$(dirname "$common")/.agb_local"
cfg="$local_dir/pc.env"
# the environment wins over the file
env_host=${AGB_PC_HOST:-} env_wow=${AGB_PC_WOW:-} env_account=${AGB_PC_ACCOUNT:-} env_dest=${AGB_SAVES_DEST:-}
if [[ -f $cfg ]]; then . "$cfg"; fi
host=${env_host:-${AGB_PC_HOST:-}}
wow=${env_wow:-${AGB_PC_WOW:-}}
wow=${wow%/}
AGB_PC_ACCOUNT=${env_account:-${AGB_PC_ACCOUNT:-}}
dest=${env_dest:-${AGB_SAVES_DEST:-$local_dir/saves}}
link="$root/playground/data/real"
# what the playground and scripts/real_smoke.lua read, then the probe's save (kept for AGBProbe work)
required=(Auctionator.lua)
# The ledger save is AuctionatorGoblin.lua; a PC not yet on the rename release still has it as ForeverAuctionatorLedger.lua (old # rename-agb: keep
# names), which is taken when there is no new file (AGB-709).
optional=(Journalator.lua Journalator_Statistics.lua AGBProbe.lua AHLedgerProbe.lua) # AHLedgerProbe.lua: the probe save from before AGB-571

# playground/data/real -> <dest>/latest. Never replaces a real folder or file, never links where git would track it.
link_latest() {
  [[ -e "$dest/latest/AuctionatorGoblin.lua" ]] || { echo "nothing to link: $dest/latest has no saves (run scripts/fetch-saves.sh)" >&2; exit 1; }
  if [[ -e "$link" && ! -L "$link" ]]; then echo "$link exists and is not a link; not touching it" >&2; exit 1; fi
  git -C "$root" check-ignore -q playground/data/real || { echo "playground/data/real is not git-ignored; refusing to link personal data into the checkout" >&2; exit 1; }
  ln -sfn "$(cd "$dest" && pwd)/latest" "$link"
  echo "linked playground/data/real -> $(readlink "$link")"
}

if [[ ${1:-} == --link ]]; then link_latest; exit 0; fi
[[ $# -eq 0 ]] || { echo "usage: scripts/fetch-saves.sh [--link]" >&2; exit 2; }
[[ -n $host && -n $wow ]] || { echo "set AGB_PC_HOST and AGB_PC_WOW (environment or $cfg)" >&2; exit 2; }

lua=${LUA:-$(command -v lua5.1 || command -v lua || true)}
mkdir -p "$dest"
chmod 700 "$dest"

# Ask the PC (read-only): is the game running, which account folder holds the save, which files exist.
read -r -d '' ps1 <<PS || true
\$ErrorActionPreference = "Stop"
\$wow = "$(printf '%s' "$wow" | tr / '\\')"
if (Get-Process -Name "Wow*" -ErrorAction SilentlyContinue) { Write-Output "AGB:RUNNING" }
\$accounts = Join-Path \$wow "WTF\\Account"
Get-ChildItem \$accounts -Directory | Where-Object { (Test-Path (Join-Path \$_.FullName "SavedVariables\\AuctionatorGoblin.lua")) -or (Test-Path (Join-Path \$_.FullName "SavedVariables\\ForeverAuctionatorLedger.lua")) } | ForEach-Object { Write-Output ("AGB:ACCOUNT:" + \$_.Name) } # rename-agb: keep
PS
enc=$(printf '%s' "$ps1" | iconv -t UTF-16LE | base64 | tr -d '\n') # portable: BSD base64 has no -w0
reply=$(ssh -o ConnectTimeout=15 "$host" "powershell -NoProfile -EncodedCommand $enc" 2>/dev/null | tr -d '\r' | grep '^AGB:' || true)

if grep -qx 'AGB:RUNNING' <<<"$reply" && [[ ${AGB_FETCH_ANYWAY:-} != 1 ]]; then
  echo "the game is running on $host: its saves are written at logout or /reload. Log out and run this again, or set AGB_FETCH_ANYWAY=1." >&2
  exit 1
fi
account=${AGB_PC_ACCOUNT:-}
if [[ -z $account ]]; then
  accounts=$(grep '^AGB:ACCOUNT:' <<<"$reply" | cut -d: -f3- || true)
  case $(printf '%s' "$accounts" | grep -c .) in
    1) account=$accounts ;;
    0) echo "no account folder under $wow/WTF/Account has AuctionatorGoblin.lua (is $host reachable?); set AGB_PC_ACCOUNT" >&2; exit 1 ;;
    *) echo "several account folders have a save; set AGB_PC_ACCOUNT to one of:" >&2; printf '  %s\n' $accounts >&2; exit 1 ;;
  esac
fi

# copy into a scratch folder inside dest, check, then move into place: a failed fetch leaves no half snapshot
scratch=$(mktemp -d "$dest/.fetch.XXXXXX") # template form: BSD (macOS) mktemp has no --suffix
trap 'rm -rf "$scratch"' EXIT
src="$host:$wow/WTF/Account/$account/SavedVariables"
for f in "${required[@]}"; do scp -q "$src/$f" "$scratch/$f" 2>/dev/null || { echo "could not copy $f from $host" >&2; exit 1; }; done
scp -q "$src/AuctionatorGoblin.lua" "$scratch/AuctionatorGoblin.lua" 2>/dev/null || scp -q "$src/ForeverAuctionatorLedger.lua" "$scratch/AuctionatorGoblin.lua" 2>/dev/null || { echo "could not copy AuctionatorGoblin.lua or ForeverAuctionatorLedger.lua from $host" >&2; exit 1; } # rename-agb: keep
for f in "${optional[@]}"; do scp -q "$src/$f" "$scratch/$f" 2>/dev/null || echo "skipped $f (not on the PC)"; done
if [[ -n $lua ]]; then
  for f in "$scratch"/*.lua; do
    SAVE=$f "$lua" -e 'assert(loadfile(os.getenv("SAVE")))' >/dev/null 2>&1 || { echo "$(basename "$f") does not parse as Lua; nothing kept" >&2; exit 1; }
  done
else
  echo "no lua on PATH: skipped the parse check"
fi
chmod 600 "$scratch"/*.lua

name=$(date +%F)
[[ -e "$dest/$name" ]] && name=$(date +%F-%H%M%S)
mv "$scratch" "$dest/$name"
trap - EXIT
chmod 700 "$dest/$name"
ln -sfn "$name" "$dest/latest"
echo "saved $(ls "$dest/$name" | wc -l | tr -d ' ') files to $dest/$name (latest -> $name)"
if [[ ! -e "$link" && ! -L "$link" ]]; then link_latest; else echo "playground/data/real already links to $(readlink "$link" 2>/dev/null || echo "a folder"); scripts/fetch-saves.sh --link repoints it"; fi
