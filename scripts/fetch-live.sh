#!/bin/bash
# A live auction house snapshot for scripts/live_smoke.lua (see playground/README.md, "Live data"):
#   scripts/fetch-live.sh [--wowauctions]
# Into $FAL_LIVE (default playground/data/live, git-ignored), from ahprice.com's documented API (2 of its 10 free
# requests an hour):
#   ahprice.csv        every item's True Value, market average and latest floor: the reference price and today's scan
#   ahprice_crafts.tsv ahprice.com's top trusted crafts
# --wowauctions (or FAL_LIVE_WOWAUCTIONS=1) adds wowauctions.net's data. Its API is private and unsanctioned (it says
# "This is a private API" and its robots.txt disallows everything): use it only when the maintainer has agreed. It
# adds, capped:
#   browse.jsonl       every item on the AH now: floor, units, class (about 150 requests)
#   crafts.tsv         the profitable crafts that sell, per profession, reagents included (about 15 requests)
#   items.tsv          item facts (quality, item level, class, vendor sell price), kept between snapshots: at most
#                      FAL_LIVE_MAX_ITEMS (default 300) new items a run
# A new snapshot empties listings/, history/ and sales/, which live_smoke.lua fills per item it looks at. Everything is
# fetched into a staging folder first: a failed run leaves the last snapshot as it was.
# Market: FAL_LIVE_RULESET (pvp, normal, rp, rppvp; default pvp), FAL_LIVE_FACTION (alliance, horde; default alliance),
# FAL_LIVE_REGION (us, eu; default us).
set -euo pipefail
DIR=${FAL_LIVE:-playground/data/live}
RULESET=${FAL_LIVE_RULESET:-pvp}
FACTION=${FAL_LIVE_FACTION:-alliance}
REGION=${FAL_LIVE_REGION:-us}
WOWAUCTIONS=${FAL_LIVE_WOWAUCTIONS:-0}
MAX_ITEMS=${FAL_LIVE_MAX_ITEMS:-300}
[ "${1:-}" = "--wowauctions" ] && WOWAUCTIONS=1
REALM="$RULESET-forever-$REGION"
MARKET="$REGION-$RULESET-$FACTION"
WA="https://api.wowauctions.net/v2"
AP="https://ahprice.com/api/v1"
UA="ForeverAuctionatorLedger live_smoke (+https://github.com/ttik3r/ForeverAuctionatorLedger)"
get() { curl -sfL -A "$UA" --max-time 30 --retry 2 "$@"; }
for tool in curl jq; do command -v $tool >/dev/null || { echo "fetch-live: needs $tool" >&2; exit 2; }; done
mkdir -p "$DIR"
cd "$DIR"
rm -rf .new
mkdir .new
trap 'rm -rf .new' EXIT

echo "ahprice.com $MARKET: prices and top crafts"
get "$AP/export/prices.csv?realm=$MARKET&faction=$FACTION" > .new/ahprice.csv
get "$AP/insights?realm=$MARKET&faction=$FACTION&limit=25" |
  jq -r '.crafts[] | [.spell_id, .name, .profession, .skill, .cost_copper, .sale_copper, .profit_copper, .trust, .velocity_tier] | @tsv' > .new/ahprice_crafts.tsv
scanned=$(awk -F, 'NR > 1 && $(NF-1) > m { m = $(NF-1) } END { print m }' .new/ahprice.csv)

if [ "$WOWAUCTIONS" = 1 ]; then
  echo "wowauctions.net $REALM $FACTION (private API, unsanctioned): browse (50 items a page)"
  first=$(get "$WA/ah/$REALM/$FACTION/browse?sort=popular&order=desc&page=1&size=50")
  total=$(echo "$first" | jq .total)
  [ "$total" -gt 0 ] 2>/dev/null || { echo "fetch-live: no items for $REALM $FACTION" >&2; exit 1; }
  echo "$first" | jq -c '.items[]' > .new/browse.jsonl
  for p in $(seq 2 $(( (total + 49) / 50 ))); do
    sleep 0.5
    get "$WA/ah/$REALM/$FACTION/browse?sort=popular&order=desc&page=$p&size=50" | jq -c '.items[]' >> .new/browse.jsonl
  done
  scanned=$(get "$WA/realms/$REALM/status" | jq -r --arg f "$FACTION" '[.auction_houses[] | select(.faction == $f) | .last_scan_at][0] // empty')
  echo "wowauctions.net: crafts"
  : > .new/crafts.tsv
  for skill in $(get "$WA/crafting/$REALM/$FACTION/professions" | jq -r '.professions[] | select(.recipe_count > 5) | .skill_line_id'); do
    sleep 0.5
    # spell, profession, name, output id, count, unit value, cost, profit, sold per day, reagents "id:count,..."
    get "$WA/crafting/$REALM/$FACTION/professions/$skill?basis=min&sort=profit&desc=true&profitable=true&selling=true&limit=500" |
      jq -r '.name as $p | .recipes[] | [.spell_id, $p, .name, .output.item_id, .output.count_min, .value, .cost, .profit,
        (.output.sales.sold_per_day // 0), ([.reagents[] | "\(.item_id):\(.count)"] | join(","))] | @tsv' >> .new/crafts.tsv
  done
fi

# the snapshot is complete: it replaces the last one, and the per-item caches of the last one go
for f in ahprice.csv ahprice_crafts.tsv browse.jsonl crafts.tsv; do
  if [ -e ".new/$f" ]; then mv ".new/$f" "$f"; else rm -f "$f"; fi
done
rm -rf listings history sales
printf 'realm\t%s\nfaction\t%s\nmarket\t%s\nscanned\t%s\nfetched\t%s\nwowauctions\t%s\n' \
  "$REALM" "$FACTION" "$MARKET" "$scanned" "$(date -u +%FT%TZ)" "$WOWAUCTIONS" > .new/meta.tsv
mv .new/meta.tsv meta.tsv

if [ "$WOWAUCTIONS" = 1 ]; then
  touch items.tsv
  jq -r '.item_id' browse.jsonl | sort -u | comm -23 - <(cut -f1 items.tsv | sort -u) | awk -v n="$MAX_ITEMS" 'NR <= n' > .new/ask
  echo "wowauctions.net: facts of $(wc -l < .new/ask | tr -d ' ') new items (at most $MAX_ITEMS a run)"
  export WA UA
  # id, quality, item level, required level, class, subclass, vendor sell price, vendor buy price
  xargs -P 3 -n 1 sh -c 'case "$1" in *[!0-9]*|"") exit 0;; esac
    curl -sfL -A "$UA" --max-time 30 "$WA/items/forever/$1" |
      jq -r "[.item_id,.quality,.item_level,.required_level,.class_id,.subclass_id,.sell_price,.buy_price] | @tsv" || true
    sleep 0.2' _ < .new/ask > .new/items.tsv
  cat .new/items.tsv >> items.tsv
fi
n() { if [ -e "$1" ]; then wc -l < "$1" | tr -d ' '; else echo 0; fi; }
echo "fetch-live: $(($(n ahprice.csv) - 1)) True Values, $(n ahprice_crafts.tsv) ahprice crafts, $(n browse.jsonl) wowauctions items, $(n crafts.tsv) crafts, $(n items.tsv) item facts in $DIR (scan $scanned)"
