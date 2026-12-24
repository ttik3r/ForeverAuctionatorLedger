#!/usr/bin/env bash
# Regenerate AuctionatorGoblin/Source/Data/DropSources.lua from the pinned upstreams in
# tools/build-drops.ts. Downloads go to $AGB_RECIPES_CACHE (default /tmp/agb-recipes), never into the repo.
# Needs bun (https://bun.sh).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
command -v bun >/dev/null || { echo "error: bun not found" >&2; exit 2; }
bun tools/build-drops.ts
out=AuctionatorGoblin/Source/Data/DropSources.lua
if command -v luac5.1 >/dev/null; then luac5.1 -p "$out"; else luajit -bl "$out" >/dev/null; fi
