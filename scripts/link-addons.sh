#!/usr/bin/env bash
# Link other add-ons from a WoW AddOns folder into the playground, so it can run them next to the ledger
# (playground/README.md, "Other add-ons"): playground/?addons=Auctionator and lua5.1 scripts/addons_smoke.lua.
#   scripts/link-addons.sh [name...]   link each add-on (default: Auctionator) as playground/addons/<name>
# The add-ons are third-party code: they are read from your install through git-ignored links, never copied into the repo.
# Environment:
#   FAL_WOW_ADDONS   the AddOns folder (default /Applications/World of Warcraft/_forever_/Interface/AddOns)
set -euo pipefail
src=${FAL_WOW_ADDONS:-/Applications/World of Warcraft/_forever_/Interface/AddOns}
root=$(cd "$(dirname "$0")/.." && pwd)
dir="$root/playground/addons"
[[ $# -gt 0 ]] || set -- Auctionator

git -C "$root" check-ignore -q playground/addons/x || { echo "playground/addons is not git-ignored; refusing to link third-party add-ons into the checkout" >&2; exit 1; }
mkdir -p "$dir"
for name in "$@"; do
  [[ -f "$src/$name/$name.toc" ]] || { echo "no $name/$name.toc in $src (set FAL_WOW_ADDONS)" >&2; exit 1; }
  link="$dir/$name"
  if [[ -e "$link" && ! -L "$link" ]]; then echo "$link exists and is not a link; not touching it" >&2; exit 1; fi
  ln -sfn "$src/$name" "$link"
  echo "linked playground/addons/$name -> $src/$name"
done
