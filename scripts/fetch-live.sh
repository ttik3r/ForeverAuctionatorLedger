#!/bin/bash
# A live auction house snapshot for scripts/live_smoke.lua (see playground/README.md, "Live data"):
#   scripts/fetch-live.sh [--no-items]
# Into $FAL_LIVE (default playground/data/live, git-ignored):
#   browse.jsonl       every item on the AH now: floor (min_buyout), avg price, units, class (wowauctions.net, Blizzard API scan)
#   ahprice.csv        every item's True Value and market average (ahprice.com export: the reference price)
#   ahprice_crafts.tsv ahprice.com's top trusted crafts
#   crafts.tsv         wowauctions.net's profitable, selling crafts per profession, reagents included
#   items.tsv          item facts (quality, item level, class, vendor sell price); kept between snapshots, only new items are asked
# A new snapshot empties listings/, history/ and sales/, which live_smoke.lua fills per item it looks at.
# Market: FAL_LIVE_RULESET (pvp, normal, rp, rppvp; default pvp), FAL_LIVE_FACTION (alliance, horde; default alliance),
# FAL_LIVE_REGION (us, eu; default us). ahprice.com's free API allows 10 requests an hour; this script makes 2.
set -e
DIR=${FAL_LIVE:-playground/data/live}
RULESET=${FAL_LIVE_RULESET:-pvp}
FACTION=${FAL_LIVE_FACTION:-alliance}
REGION=${FAL_LIVE_REGION:-us}
REALM="$RULESET-forever-$REGION"
MARKET="$REGION-$RULESET-$FACTION"
WA="https://api.wowauctions.net/v2"
AP="https://ahprice.com/api/v1"
UA="ForeverAuctionatorLedger live_smoke (+https://github.com/ttik3r/ForeverAuctionatorLedger)"
get() { curl -sfL -A "$UA" --retry 2 "$@"; }
for tool in curl jq; do command -v $tool >/dev/null || { echo "fetch-live: needs $tool" >&2; exit 2; }; done
mkdir -p "$DIR"
cd "$DIR"

echo "wowauctions.net $REALM $FACTION: browse (50 items a page)"
first=$(get "$WA/ah/$REALM/$FACTION/browse?sort=popular&order=desc&page=1&size=50")
total=$(echo "$first" | jq .total)
[ "$total" -gt 0 ] 2>/dev/null || { echo "fetch-live: no items for $REALM $FACTION" >&2; exit 1; }
echo "$first" | jq -c '.items[]' > browse.jsonl.tmp
for p in $(seq 2 $(( (total + 49) / 50 ))); do
  sleep 0.5
  get "$WA/ah/$REALM/$FACTION/browse?sort=popular&order=desc&page=$p&size=50" | jq -c '.items[]' >> browse.jsonl.tmp
done
mv browse.jsonl.tmp browse.jsonl
scanned=$(get "$WA/realms/$REALM/status" | jq -r --arg f "$FACTION" '[.auction_houses[] | select(.faction == $f) | .last_scan_at][0] // empty')

echo "wowauctions.net: crafts"
: > crafts.tsv.tmp
for skill in $(get "$WA/crafting/$REALM/$FACTION/professions" | jq -r '.professions[] | select(.recipe_count > 5) | .skill_line_id'); do
  sleep 0.5
  # spell, profession, name, output id, count, unit value, cost, profit, sold per day, reagents "id:count,..."
  get "$WA/crafting/$REALM/$FACTION/professions/$skill?basis=min&sort=profit&desc=true&profitable=true&selling=true&limit=500" |
    jq -r '.name as $p | .recipes[] | [.spell_id, $p, .name, .output.item_id, .output.count_min, .value, .cost, .profit,
      (.output.sales.sold_per_day // 0), ([.reagents[] | "\(.item_id):\(.count)"] | join(","))] | @tsv' >> crafts.tsv.tmp
done
mv crafts.tsv.tmp crafts.tsv

echo "ahprice.com $MARKET: prices and top crafts"
get "$AP/export/prices.csv?realm=$MARKET&faction=$FACTION" > ahprice.csv.tmp && mv ahprice.csv.tmp ahprice.csv
get "$AP/insights?realm=$MARKET&faction=$FACTION&limit=25" |
  jq -r '.crafts[] | [.spell_id, .name, .profession, .skill, .cost_copper, .sale_copper, .profit_copper, .trust, .velocity_tier] | @tsv' > ahprice_crafts.tsv

rm -rf listings history sales
printf 'realm\t%s\nfaction\t%s\nmarket\t%s\nscanned\t%s\nfetched\t%s\n' "$REALM" "$FACTION" "$MARKET" "$scanned" "$(date -u +%FT%TZ)" > meta.tsv

if [ "$1" != "--no-items" ]; then
  touch items.tsv
  missing=$(jq -r '.item_id' browse.jsonl | sort -u | comm -23 - <(cut -f1 items.tsv | sort -u) | wc -l | tr -d ' ')
  echo "wowauctions.net: facts of $missing new items (the first run asks for every item: about 10 minutes)"
  export WA UA
  # id, quality, item level, required level, class, subclass, vendor sell price, vendor buy price
  jq -r '.item_id' browse.jsonl | sort -u | comm -23 - <(cut -f1 items.tsv | sort -u) |
    xargs -P 3 -I{} sh -c 'curl -sfL -A "$UA" "$WA/items/forever/{}" | jq -r "[.item_id,.quality,.item_level,.required_level,.class_id,.subclass_id,.sell_price,.buy_price] | @tsv"; sleep 0.2' >> items.tsv
fi
echo "fetch-live: $(wc -l < browse.jsonl | tr -d ' ') items, $(wc -l < crafts.tsv | tr -d ' ') crafts, $(($(wc -l < ahprice.csv) - 1)) True Values, $(cat items.tsv 2>/dev/null | wc -l | tr -d ' ') item facts in $DIR (scan $scanned)"
