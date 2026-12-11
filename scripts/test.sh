#!/usr/bin/env bash
# Run the offline tests from the repo root: every tests/*.lua file, or the files given.
# LUA picks the interpreter (default lua5.1, as in the client; LUA=luajit works too). LUA="lua5.1 luajit" runs every
# file under each, in one pool.
# Each file runs in its own process, -j at a time (default: one per core). The files that take longest start first
# (LONG below, then by size). Output is kept per file: only a failing file prints its output.
# Usage: scripts/test.sh [-j N] [tests/<file>.lua ...]
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
read -r -a luas <<< "${LUA:-lua5.1}"
jobs=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 2)
case "${1:-}" in
  -j) jobs=${2:-}; shift 2 || true ;;
  -j*) jobs=${1#-j}; shift ;;
esac
case "$jobs" in ''|*[!0-9]*|0) echo 'usage: scripts/test.sh [-j N] [tests/<file>.lua ...]' >&2; exit 2 ;; esac
[ ${#luas[@]} -gt 0 ] || luas=(lua5.1)
for lua in "${luas[@]}"; do
  command -v "$lua" >/dev/null || { echo "error: $lua not found (set LUA=luajit, or install Lua 5.1)" >&2; exit 2; }
done
if [ $# -gt 0 ]; then files=("$@"); else files=(tests/*.lua); fi
for t in "${files[@]}"; do [ -f "$t" ] || { echo "error: no test file $t" >&2; exit 2; }; done

logs=$(mktemp -d "${TMPDIR:-/tmp}/fal-tests.XXXXXX") || exit 2
trap 'rm -rf "$logs"' EXIT
# The longest runs first: ui_layout's locale processes and ui_smoke's functional checks take minutes, the rest seconds.
LONG=" tests/ui_smoke.lua tests/ui_layout.lua tests/run.lua "
# A run's log and exit code are named after its interpreter and file index, so no two runs share a path.
for l in "${!luas[@]}"; do
  for i in "${!files[@]}"; do
    t=${files[$i]} size=$(wc -c < "${files[$i]}")
    case "$LONG" in *" $t "*) size=$((size + 100000000)) ;; esac
    printf '%s\t%s\t%s\t%s\n' "$size" "$l.$i" "${luas[$l]}" "$t"
  done
done | sort -rn | cut -f2- | tr '\t\n' '\0\0' |
  LOGS="$logs" xargs -0 -n 3 -P "$jobs" sh -c \
    'start=$(date +%s); "$2" "$3" > "$LOGS/$1.log" 2>&1; rc=$?; echo "$rc $(( $(date +%s) - start ))" > "$LOGS/$1.rc"' sh

failed=() times=()
for l in "${!luas[@]}"; do
  for i in "${!files[@]}"; do
    read -r rc secs < "$logs/$l.$i.rc" 2>/dev/null || { rc=x; secs=0; }
    tag="${files[$i]}"; [ ${#luas[@]} -gt 1 ] && tag="${luas[$l]} $tag"
    times+=("$secs $tag")
    [ "$rc" = 0 ] && continue
    failed+=("$tag")
    printf '== FAIL %s (exit %s, %ss)\n' "$tag" "$rc" "$secs"
    cat "$logs/$l.$i.log"
    echo
  done
done
if [ ${#failed[@]} -gt 0 ]; then
  echo "failed (${#failed[@]}):" >&2
  printf '  %s\n' "${failed[@]}" >&2
  exit 1
fi
echo "all ${#files[@]} test file(s) passed (${luas[*]}, -j $jobs); slowest:"
printf '%s\n' "${times[@]}" | sort -rn | head -5 | sed 's/^\([0-9]*\) /  \1s  /'
