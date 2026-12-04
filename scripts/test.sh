#!/usr/bin/env bash
# Run the offline tests from the repo root: every tests/*.lua file, or the files given.
# LUA picks the interpreter (default lua5.1, as in the client; LUA=luajit works too).
# Usage: scripts/test.sh [tests/<file>.lua ...]
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
LUA=${LUA:-lua5.1}
command -v "$LUA" >/dev/null || { echo "error: $LUA not found (set LUA=luajit, or install Lua 5.1)" >&2; exit 2; }
if [ $# -gt 0 ]; then files=("$@"); else files=(tests/*.lua); fi
failed=()
for t in "${files[@]}"; do
  echo "== $t"
  "$LUA" "$t" || failed+=("$t")
done
if [ ${#failed[@]} -gt 0 ]; then
  echo "failed: ${failed[*]}" >&2
  exit 1
fi
echo "all ${#files[@]} test file(s) passed"
