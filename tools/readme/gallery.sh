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
[[ "$WANT" == *" shopping "* ]] && WANT="$WANT ah-panel "         # one Auctionator boot for both panel pictures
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
# The playground fetches every add-on file at once; http.server's listen queue of 5 drops some, so a queue of 256.
# no-store: the browser profile outlives the run, and a cached capture would put an old picture in the composition.
python3 - "$PORT" "$WEB" >/dev/null 2>&1 <<'PY' & SRV=$!; disown   # local only
import functools, http.server, sys
class Server(http.server.ThreadingHTTPServer): request_queue_size = 256
class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass
    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()
Server(("127.0.0.1", int(sys.argv[1])), functools.partial(Quiet, directory=sys.argv[2])).serve_forever()
PY
sleep 1
kill -0 "$SRV" 2>/dev/null || { echo "http.server on port $PORT did not start" >&2; exit 1; }

# ---- capture ---------------------------------------------------------------------------------------------------
# pg.* is the playground's test hook; coordinates are UI pixels (1280x800), canvas shows 1:1 at 2560x1600.
# Controls are found in Lua (a frame's centre, or a visible text), so a new tab never moves a click.
click() { $P eval "pg.click($1,$2${3:+,$3})" >/dev/null; sleep .8; $P eval "pg.move(5,5)" >/dev/null; sleep .8; }
raw()   { $P screenshot '#screen' --filename="$CAP/raw.png" >/dev/null || { sleep 1; $P screenshot '#screen' --filename="$CAP/raw.png" >/dev/null; }; }   # one retry: a screenshot fails now and then
win()   { raw; ffmpeg -loglevel error -y -i "$CAP/raw.png" -vf "crop=1928:1210:310:185,format=rgb24" -map_metadata -1 "$CAP/$1.png"; }   # the window, 2x
lua()   { local js; js=$(python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$1"); $P eval "pg.state.lua.doString($js)" | sed -n 2p | tr -d '"'; }
boot()  {   # load the playground and wait for its status line; a file the server dropped fails the boot, so retry
  local st
  for _ in 1 2 3; do
    $P eval "location.href='/playground/$1'" >/dev/null; sleep 3
    for _ in $(seq 40); do
      st=$($P --raw eval "document.getElementById('status').textContent + ' errors=' + pg.state.errors" 2>/dev/null || true)
      case "$st" in '"Running'*' errors=0"') sleep 2; gal_setup; return ;; '"Running'*|'"Startup failed'*) break ;; esac
      sleep .5
    done
  done
  echo "the playground did not start: $1 ($st)" >&2; exit 1
}
gal_setup() {   # after every boot: the click helpers, and the minimap out of the crops
  lua "$(cat <<'LUA'
-- The playground mock has C_Item.GetItemInfo but no global GetItemInfo, so disenchant values stay empty without this.
GetItemInfo = GetItemInfo or C_Item.GetItemInfo
AHLedger.ItemStats.Invalidate(); AHLedger.SellAdvisor.Request()
if Minimap then Minimap:Hide() end
function GAL_pt(f) PG.tick(0); local x, y = f:GetCenter(); return string.format("%d %d", math.floor(x + .5), math.floor(PG.SH - y + .5)) end
local function plain(s) return ((tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub(" x%d+$", ""))) end
function GAL_text(label, nth)   -- the nth fontstring on screen showing label (a trailing " xN" count ignored)
  PG.tick(0); nth = tonumber(nth) or 1
  local seen, last = 0, nil
  for _, p in ipairs(PG.drawList(true)) do
    if p.k == "t" and p.o ~= last and p.o and plain(p.o._text) == label then
      last = p.o; seen = seen + 1
      if seen == nth then return string.format("%d %d", math.floor(p.x + 4), math.floor(p.y + .5)) end
    end
  end
  return "none"
end
function GAL_rect(f)   -- left top width height, UI pixels
  local s = f:GetEffectiveScale()
  return string.format("%d %d %d %d", f:GetLeft() * s, PG.SH - f:GetTop() * s, f:GetWidth() * s, f:GetHeight() * s)
end
-- geq alpha test (2x pixels, origin ox oy) covering the frame and its shown children: the AH panel, its side tabs
-- (padded for their tab frame art) and the Open Ledger button, so the stage around them goes transparent
function GAL_mask(f, ox, oy)
  local out = {}
  local function add(r, pad)
    local s = r:GetEffectiveScale()
    local l, t = r:GetLeft() * s, PG.SH - r:GetTop() * s
    out[#out + 1] = string.format("between(X,%d,%d)*between(Y,%d,%d)", (l - pad) * 2 - ox,
      (l + r:GetWidth() * s + pad) * 2 - ox, (t - pad) * 2 - oy, (t + r:GetHeight() * s + pad) * 2 - oy)
  end
  add(f, 0)
  for _, c in ipairs({ f:GetChildren() }) do if c:IsShown() and c:GetLeft() then add(c, c.key and 4 or 0) end end
  return table.concat(out, "+")
end
return 1
LUA
)" >/dev/null
}
at()    { local xy; xy=$(lua "return GAL_pt($1)"); [ -n "$xy" ] || { echo "no frame $1" >&2; exit 1; }; click $xy; }   # click a frame
tap()   { local xy; xy=$(lua "return GAL_text('$1', ${2:-1})"); [ "$xy" != none ] || { echo "no '$1' on screen" >&2; exit 1; }; click $xy ${3:-}; }
typein() {   # type into an edit box, replacing what it held
  at "$1"
  for _ in 1 2 3 4 5 6 7 8; do $P eval "pg.key('Backspace')" >/dev/null; done
  local i; for ((i = 0; i < ${#2}; i++)); do $P eval "pg.char('${2:i:1}')" >/dev/null; done
  $P eval "pg.key('Enter')" >/dev/null; sleep .8
}
cropf() {   # cropf <out> <frame>: that frame at 2x
  set -- "$1" $(lua "return GAL_rect($2)")
  sleep .5; raw
  ffmpeg -loglevel error -y -i "$CAP/raw.png" -map_metadata -1 -vf "format=rgb24,crop=$(awk -v l="$2" -v t="$3" -v w="$4" -v h="$5" 'BEGIN{printf "%d:%d:%d:%d", w*2, h*2, l*2, t*2}')" "$CAP/$1.png"
}
LOGO="183 128"; V="AHLedger.UI.GetWindow().view"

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
  click $LOGO                                                            # Ledger mode
  if want ledger; then win ledger; fi
  if want looks; then   # the Ledger page in each skin (Settings > Look), switched live so every tile shows the same data
    for k in stone blizzard classicdark terminal ellesmere; do
      lua "AHLEDGER_DB.settings.skin = '$k'; AHLedger.UI.ApplyAll(); return 1" >/dev/null; sleep 1.5; win "skin-$k"
    done
    lua "AHLEDGER_DB.settings.skin = 'stone'; AHLedger.UI.ApplyAll(); return 1" >/dev/null; sleep 1
  fi
  if want farming; then at "$V.tabs.farming"; at "$V.pages.farming.viewButtons.mobs"; tap "Silk Cloth"; win farming; fi   # who drops it
  if want stash; then at "$V.tabs.bags"; tap Stash; win stash; fi
  click $LOGO                                                            # Goblinomics
  if want goblinomics; then at "$V.tradeTabs.plan"; tap "Craft and sell"; win goblinomics; fi   # a row and why it is there
  if want activity; then at "$V.tradeTabs.activity"; win activity; fi
  if want crafts; then at "$V.tradeTabs.crafts"; win crafts; fi
  if want results; then at "$V.tradeTabs.stats"; tap Results; win results; fi
  if want sniper; then   # the demo dips sit at 72-84% of usual, so the buy price goes to 90% (Settings > Goblinomics > Sniper)
    lua "AHLedger.UI.Settings().sniperDefaultPct = 0.9; AHLedger.Data.Changed(); return 1" >/dev/null
    at "$V.tradeTabs.snipe"
    typein "$V.pages.goldmaking.minProfitBox" 1s; typein "$V.pages.goldmaking.maxPriceBox" 50g
    raw; ffmpeg -loglevel error -y -i "$CAP/raw.png" -vf "crop=1928:985:310:185,format=rgb24" -map_metadata -1 "$CAP/sniper.png"   # down to the deals you bought, not the empty scan list
  fi
  if want disenchant; then at "$V.tradeTabs.bags"; lua "AHLedger.UI.OpenDisenchant(); return 1" >/dev/null; sleep 1.5
    de="AHLedgerDEButton:GetParent():GetParent()"
    cropf disenchant "$de"
    # The intro and the column headers keep two lines' height for the locales that wrap them (UI/DEHelper.lua), which
    # leaves an empty band in English: cut it out between the end of the intro and the top of the header text.
    read -r cut0 cut1 <<<"$(lua "local f = $de; local s, t = f:GetEffectiveScale(), f:GetTop(); return string.format('%d %d', (t - f.intro:GetTop() + f.intro:GetStringHeight() + 6) * s * 2, (t - f.head:GetBottom() - f.head.faction:GetStringHeight() - 8) * s * 2)")"
    ffmpeg -loglevel error -y -i "$CAP/disenchant.png" -filter_complex \
      "[0]split[a][b];[a]crop=iw:$cut0:0:0[t];[b]crop=iw:ih-$cut1:0:$cut1[u];[t][u]vstack,format=rgb24" -map_metadata -1 "$CAP/de.png"
    mv "$CAP/de.png" "$CAP/disenchant.png"
    lua "AHLedger.UI.CloseDisenchant(); return 1" >/dev/null; fi
  if want tooltips; then
    $P eval "pg.slash('/fal kept Black Lotus')" >/dev/null; sleep 1
    lua "AHLedger.UI.GetWindow():Hide(); return 1" >/dev/null; sleep .8   # the tooltips sit on the bare stage
    tip ah 14048; tip vendor 2838; tip keep 13468
  fi
  if want languages; then   # the Ledger page on a Russian client in Ledger mode, and on a Chinese one in Goblinomics
    boot "?locale=ruRU"; click $LOGO; win lang-ru
    boot "?locale=zhCN"; win lang-zh
  fi
  if want ah-panel; then   # its own boot, last
    if scripts/link-addons.sh >/dev/null 2>&1 && [ -e playground/addons/Auctionator ]; then
      boot "?addons=Auctionator"
      $P eval "document.querySelector('input[value=ah]').click()" >/dev/null; sleep 3
      # the panel, its tabs and Open Ledger, no Auctionator edges; the stage around them goes transparent (cutout kind)
      panelshot() {
        raw; ffmpeg -loglevel error -y -i "$CAP/raw.png" -map_metadata -1 -vf "crop=626:1136:1814:212,format=rgba,geq=r='r(X,Y)':g='g(X,Y)':b='b(X,Y)':a='if($(lua "return GAL_mask(AHLedger.UI.AHPanelFrame(), 1814, 212)"),255,0)'" "$CAP/$1.png"
      }
      if want shopping; then   # right-click > Add to shopping list on panel rows, then the ribbon right of the X and back
        for it in "Black Lotus" "Arcane Crystal" Icecap "Truesilver Bar" "Mithril Ore"; do tap "$it" 1 2; tap "Add to shopping list"; done
        at "AHLedger.UI.AHPanelFrame().shopTab"
        panelshot shopping
        at "AHLedger.UI.AHPanelFrame().shopTab"
      fi
      click 478 658                                                       # Auctionator's Selling tab
      click 140 492                                                       # a Trade Goods bag item
      panelshot ah-panel
    else
      echo "SKIP ah-panel, shopping: Auctionator is not installed (set FAL_WOW_ADDONS, see playground/README.md)" >&2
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
