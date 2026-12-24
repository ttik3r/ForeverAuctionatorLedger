#!/bin/bash
# A live auction house snapshot for scripts/live_smoke.lua (see playground/README.md, "Live data"):
#   scripts/fetch-live.sh
# Into $FAL_LIVE (default playground/data/live, git-ignored), from ahprice.com's documented API (2 of its 10 free
# requests an hour):
#   ahprice.csv        every item's True Value, market average and latest floor: the reference price and today's scan
#   ahprice_crafts.tsv ahprice.com's top trusted crafts
#   meta.tsv           the market and when it was scanned
# Everything is fetched into a staging folder first: a failed run leaves the last snapshot as it was.
# Market: FAL_LIVE_RULESET (pvp, normal, rp, rppvp; default pvp), FAL_LIVE_FACTION (alliance, horde; default alliance),
# FAL_LIVE_REGION (us, eu; default us).
set -euo pipefail
DIR=${FAL_LIVE:-playground/data/live}
RULESET=${FAL_LIVE_RULESET:-pvp}
FACTION=${FAL_LIVE_FACTION:-alliance}
REGION=${FAL_LIVE_REGION:-us}
REALM="$RULESET-forever-$REGION"
MARKET="$REGION-$RULESET-$FACTION"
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
# the newest last_seen_at (second to last column): when ahprice.com last saw the AH
scanned=$(awk -F, 'NR > 1 && $(NF-1) > m { m = $(NF-1) } END { print m }' .new/ahprice.csv)
printf 'realm\t%s\nfaction\t%s\nmarket\t%s\nscanned\t%s\nfetched\t%s\n' \
  "$REALM" "$FACTION" "$MARKET" "$scanned" "$(date -u +%FT%TZ)" > .new/meta.tsv

# the snapshot is complete: it replaces the last one
for f in ahprice.csv ahprice_crafts.tsv meta.tsv; do mv ".new/$f" "$f"; done
echo "fetch-live: $(($(wc -l < ahprice.csv) - 1)) True Values, $(wc -l < ahprice_crafts.tsv | tr -d ' ') ahprice crafts in $DIR (scan $scanned)"
