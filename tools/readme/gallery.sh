#!/usr/bin/env bash
# The CurseForge gallery: 1920x1080 JPGs of the real add-on (playground, generated demo data only) on the dark brand
# tile with a gold frame, each with the title and line from tools/readme/gallery/shots.json.
# Needs: python3, playwright-cli, ffmpeg, jq, nc, network (art + wasmoon), the brand fonts in tools/readme/.cache/
# (bun tools/readme/brand.ts), and Auctionator linked for ah-panel (scripts/link-addons.sh).
#
# Usage: tools/readme/gallery.sh [slug ...]      (no slug: all of shots.json)
#   OUT=dir       where the JPGs go (default docs/curseforge/gallery)
#   SKIP_CAPTURE=1  reuse the captures in tools/readme/.cache/gallery/ and only compose
#   ONLY_CAPTURE=1  capture only
#   QUALITY=n     ffmpeg JPG quality, 2 (best) to 31 (default 3)
# The sets for tooltips and ah-panel need the playground's Auctionator mode; every capture is demo data, never ?data=real.
set -euo pipefail
cd "$(dirname "$0")/../.."
ROOT=$PWD
OUT=${OUT:-docs/curseforge/gallery}
PORT=${PORT:-8751}; S=fal-gallery; P="playwright-cli -s=$S"
CFG=tools/readme/gallery/playwright.json   # headless Chromium, forced sRGB: no display profile, no HDR/P3
CAP=tools/readme/.cache/gallery
SHOTS=tools/readme/gallery/shots.json
for slug in "$@"; do
  jq -e --arg s "$slug" 'any(.[]; .slug == $s)' "$SHOTS" >/dev/null || { echo "unknown slug: $slug (see $SHOTS)" >&2; exit 1; }
done
for f in Cinzel Marcellus; do
  [ -s "tools/readme/.cache/$f.ttf" ] || { echo "missing tools/readme/.cache/$f.ttf: run bun tools/readme/brand.ts" >&2; exit 1; }
done
mkdir -p "$CAP" "$OUT"
WANT=" $* "
[[ "$WANT" == *" modes "* ]] && WANT="$WANT ledger goblinomics "   # slides reuse the window captures
[[ "$WANT" == *" gold "* ]] && WANT="$WANT goblinomics crafts "
want() { [ "$WANT" = "  " ] || [[ "$WANT" == *" $1 "* ]]; }

# The server sees only what the playground and compose.html load, never the rest of the checkout (.fal_local, saves).
WEB=$(mktemp -d)
cleanup() { $P close >/dev/null 2>&1 || true; [ -n "${SRV:-}" ] && kill "$SRV" 2>/dev/null || true; rm -f "$WEB/playground" "$WEB/ForeverAuctionatorLedger" "$WEB/tools/readme/gallery" "$WEB/tools/readme/.cache"; rmdir "$WEB/tools/readme" "$WEB/tools" "$WEB" 2>/dev/null || true; }
trap cleanup EXIT
mkdir -p "$WEB/tools/readme"
ln -s "$ROOT/playground" "$WEB/playground"; ln -s "$ROOT/ForeverAuctionatorLedger" "$WEB/ForeverAuctionatorLedger"
ln -s "$ROOT/tools/readme/gallery" "$WEB/tools/readme/gallery"; ln -s "$ROOT/tools/readme/.cache" "$WEB/tools/readme/.cache"
python3 playground/fetch_art.py >/dev/null
if nc -z 127.0.0.1 "$PORT" 2>/dev/null; then echo "port $PORT is taken; set PORT=" >&2; exit 1; fi
python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$WEB" >/dev/null 2>&1 & SRV=$!; disown   # local only
sleep 1
kill -0 "$SRV" 2>/dev/null || { echo "http.server on port $PORT did not start" >&2; exit 1; }

# ---- capture ---------------------------------------------------------------------------------------------------
# pg.* is the playground's test hook; coordinates are UI pixels (1280x800), canvas shows 1:1 at 2560x1600.
click() { $P eval "pg.click($1,$2)" >/dev/null; sleep .8; $P eval "pg.move(5,5)" >/dev/null; sleep .8; }
raw()   { $P screenshot '#screen' --filename="$CAP/raw.png" >/dev/null; }
win()   { raw; ffmpeg -loglevel error -y -i "$CAP/raw.png" -vf "crop=1928:1210:310:185,format=rgb24" -map_metadata -1 "$CAP/$1.png"; }   # the window, 2x
lua()   { local js; js=$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$1"); $P eval "pg.state.lua.doString($js)" | sed -n 2p | tr -d '"'; }
boot()  { $P eval "location.href='/playground/$1'" >/dev/null; sleep 9; }
LOGO="183 128"; T_LEDGER="250 149"; T_PLAN="309 149"; T_ACT="432 149"; T_CRAFTS="551 149"
T_BAGS="809 149"; T_STATS="866 149"

# tooltip <slug> <item id> [slash]: the item's tooltip as the add-on builds it (shown at the playground's top right), cropped at 2x
tip() {
  local rect
  rect=$(lua "$(cat <<LUA
PG.mods.shift = false
local id = $2
for _, f in ipairs(GameTooltip._hooks and GameTooltip._hooks.OnTooltipCleared or {}) do f(GameTooltip) end
GameTooltip:SetOwner(UIParent, "ANCHOR_NONE")
GameTooltip:SetItemByID(id)
table.remove(GameTooltip._lines, 2)   -- drop the playground mock Item ID line (the game has none)
AHLedger.Tooltip.Process(GameTooltip, { id = id })
GameTooltip:Show()
return table.concat({ GameTooltip:GetLeft(), 800 - GameTooltip:GetTop(), GameTooltip:GetWidth(), GameTooltip:GetHeight() }, " ")
LUA
)")
  sleep 1.2; raw
  set -- "$1" $rect
  ffmpeg -loglevel error -y -i "$CAP/raw.png" -map_metadata -1 -vf "format=rgb24,crop=$(awk -v l="$2" -v t="$3" -v w="$4" -v h="$5" 'BEGIN{printf "%d:%d:%d:%d", w*2+1, h*2+1, l*2, t*2}')" "$CAP/tip-$1.png"
}

capture() {
  boot ""; $P resize 2984 1700 >/dev/null; sleep 4
  if want ledger; then click $LOGO; win ledger; click $LOGO; fi          # Ledger mode and back to Goblinomics
  if want goblinomics; then click $T_PLAN; click 391 377; win goblinomics; fi
  if want activity; then click $T_ACT; win activity; fi
  if want crafts; then click $T_CRAFTS; click 228 237; win crafts; fi
  if want results; then click $T_STATS; click 218 301; win results; fi
  if want looks; then   # the Ledger page in each skin (Settings > Look), Ledger mode, switched live so every tile shows the same data
    click $T_LEDGER; click $LOGO
    for k in stone blizzard terminal ellesmere; do
      lua "AHLEDGER_DB.settings.skin = '$k'; AHLedger.UI.ApplyAll(); return 1" >/dev/null; sleep 1.5; win "skin-$k"
    done
    lua "AHLEDGER_DB.settings.skin = 'stone'; AHLedger.UI.ApplyAll(); return 1" >/dev/null; click $LOGO
  fi
  if want tooltips; then
    $P eval "pg.slash('/fal kept Black Lotus')" >/dev/null; sleep 1
    click 1104 121                                                        # close the window: the tooltips sit on the bare stage
    tip ah 14048; tip vendor 2838; tip keep 13468
  fi
  if want ah-panel; then   # its own boot, last
    if scripts/link-addons.sh >/dev/null 2>&1 && [ -e playground/addons/Auctionator ]; then
      boot "?addons=Auctionator"
      $P eval "document.querySelector('input[value=ah]').click()" >/dev/null; sleep 3
      click 478 658                                                       # Selling tab
      click 151 478                                                       # a Trade Goods bag item
      raw; ffmpeg -loglevel error -y -i "$CAP/raw.png" -vf "crop=498:1135:1817:215,format=rgb24" -map_metadata -1 "$CAP/ah-panel.png"   # the panel only, no Auctionator edges
    else
      echo "SKIP ah-panel: Auctionator is not installed (set FAL_WOW_ADDONS, see playground/README.md)" >&2
    fi
  fi
}

# ---- compose ---------------------------------------------------------------------------------------------------
compose() {
  $P resize 1920 1080 >/dev/null
  while read -r n slug; do
    want "$slug" || continue
    $P goto "http://127.0.0.1:$PORT/tools/readme/gallery/compose.html?slug=$slug" >/dev/null
    for _ in $(seq 40); do [ "$($P --raw eval 'document.title')" = '"ready"' ] && break; sleep .5; done
    [ "$($P --raw eval 'document.title')" = '"ready"' ] || { echo "compose.html did not get ready for $slug (images or fonts)" >&2; exit 1; }
    $P screenshot --filename="$CAP/shot.png" >/dev/null
    ffmpeg -loglevel error -y -i "$CAP/shot.png" -map_metadata -1 -q:v "${QUALITY:-3}" -pix_fmt yuvj420p "$OUT/$n-$slug.jpg"
    ls -l "$OUT/$n-$slug.jpg" | awk '{printf "%s %d KB\n", $9, $5/1024}'
  done < <(jq -r '.[] | "\(.n) \(.slug)"' "$SHOTS")
}

if [ -z "${SKIP_CAPTURE:-}" ]; then
  $P open "http://127.0.0.1:$PORT/playground/" --config="$CFG" >/dev/null
  capture
else
  $P open "about:blank" --config="$CFG" >/dev/null
fi
[ -n "${ONLY_CAPTURE:-}" ] || compose
