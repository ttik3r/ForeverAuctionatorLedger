#!/usr/bin/env bash
# Regenerates docs/media/{hero.gif,ledger.png,goblinomics.png,stats.png,ah-panel.png}
# from the playground (generated demo data only). Needs: python3, playwright-cli, ffmpeg, network (art + wasmoon).
# Usage: tools/readme/capture.sh   (from anywhere; run from a checkout)
set -euo pipefail
cd "$(dirname "$0")/../.."
PORT=${PORT:-8731}; S=agb-media; W=836
P=${P:-"playwright-cli -s=$S"}   # P=playwright-cli: the nameless session
TMP=$(mktemp -d); mkdir -p docs/media
cleanup() { $P close >/dev/null 2>&1 || true; [ -n "${SRV:-}" ] && kill "$SRV" 2>/dev/null || true; rm -rf "$TMP"; }
trap cleanup EXIT

python3 playground/fetch_art.py >/dev/null            # Blizzard art into git-ignored playground/art/
# Local only: the server shows the whole checkout, .agb_local/ and sandbox/ included.
if nc -z 127.0.0.1 "$PORT" 2>/dev/null; then echo "port $PORT is taken; set PORT=" >&2; exit 1; fi
python3 playground/serve.py "$PORT" >/dev/null 2>&1 & SRV=$!
sleep 1
kill -0 "$SRV" 2>/dev/null || { echo "http.server on port $PORT did not start" >&2; exit 1; }
$P open "http://127.0.0.1:$PORT/playground/" >/dev/null
$P resize 2984 1700 >/dev/null                          # canvas shows 1:1 at 2560x1600 (2x of the 1280x800 UI)
sleep 5

# pg.* is the playground's test hook; coordinates are UI pixels (1280x800).
click() { $P eval "pg.click($1,$2)" >/dev/null; sleep .8; $P eval "pg.move(5,5)" >/dev/null; sleep .8; }
raw()   { $P screenshot '#screen' --filename="$TMP/raw.png" >/dev/null; }
# crop the add-on window (hides the playground chrome and the stage), scale to 836 wide
win()   { raw; ffmpeg -loglevel error -y -i "$TMP/raw.png" -vf "crop=1928:1210:310:185,scale=$W:-1:flags=lanczos" "$1"; }
frame() { win "$TMP/f$1.png"; echo "$2" >>"$TMP/durations"; }   # frame <n> <seconds>

LOGO="183 128"; T_LEDGER="250 149"; T_PLAN="309 149"; T_STATS="865 149"

click $LOGO                                   # Goblinomics -> Ledger mode
win docs/media/ledger.png; frame 1 2.2
click $LOGO                                   # back to Goblinomics
frame 2 1.2
click $T_PLAN;  frame 3 1.4
click 391 377                                 # select a Plan row
win docs/media/goblinomics.png; frame 4 2.4
click $T_STATS; frame 5 1.2
click 218 301                                 # Stats > Results
win docs/media/stats.png; frame 6 2.2
click $T_LEDGER; frame 7 1.0
click $LOGO                                   # Ledger mode again = frame 1, the loop closes

# hero.gif: variable-duration frames, one palette
i=1; : >"$TMP/list"
for d in $(cat "$TMP/durations"); do printf "file 'f%s.png'\nduration %s\n" $i $d >>"$TMP/list"; i=$((i+1)); done
echo "file 'f7.png'" >>"$TMP/list"
ffmpeg -loglevel error -y -f concat -safe 0 -i "$TMP/list" -vf "fps=12,split[a][b];[a]palettegen=max_colors=192:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=3" -loop 0 docs/media/hero.gif

# ah-panel.png: the side panel docked to the Blizzard-like AH window with Auctionator's Selling tab and a
# bag item selected (post price hint). Needs the real Auctionator, linked into git-ignored playground/addons/.
if scripts/link-addons.sh >/dev/null 2>&1 && [ -e playground/addons/Auctionator ]; then
  $P eval "location.href='/playground/?addons=Auctionator'" >/dev/null; sleep 8   # generated demo data, never ?data=real
  $P eval "document.querySelector('input[value=ah]').click()" >/dev/null; sleep 3
  click 478 658                               # Selling tab
  click 151 478                               # a Trade Goods bag item
  raw; ffmpeg -loglevel error -y -i "$TMP/raw.png" -vf "crop=1470:1130:860:215,scale=$W:-1:flags=lanczos" docs/media/ah-panel.png
else
  echo "SKIP ah-panel.png: Auctionator not installed (set AGB_WOW_ADDONS, see playground/README.md); kept the existing file" >&2
fi
ls -l docs/media
