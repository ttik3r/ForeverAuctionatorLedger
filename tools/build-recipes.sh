#!/usr/bin/env bash
# Regenerate ForeverAuctionatorLedger/Source/Data/RecipeSources.lua and NoDisenchant.lua from the pinned upstreams in
# tools/build-recipes.ts, and Trainers.lua from tools/build-trainers.ts. Downloads go to $FAL_RECIPES_CACHE (default
# /tmp/fal-recipes), never into the repo.
# Needs bun (https://bun.sh).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
command -v bun >/dev/null || { echo "error: bun not found" >&2; exit 2; }
bun tools/build-recipes.ts
bun tools/build-trainers.ts
for out in ForeverAuctionatorLedger/Source/Data/RecipeSources.lua ForeverAuctionatorLedger/Source/Data/NoDisenchant.lua ForeverAuctionatorLedger/Source/Data/Trainers.lua; do
  if command -v luac5.1 >/dev/null; then luac5.1 -p "$out"; else luajit -bl "$out" >/dev/null; fi
done
