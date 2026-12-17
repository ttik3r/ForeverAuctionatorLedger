#!/usr/bin/env bash
# Manual pre-release gate (skills/fal-release-test/SKILL.md). --quick is a diagnostic, not a release pass.
# FAL_BROWSER=1 adds the browser playground pass (about 5 minutes); pull requests click through the playground.
set -uo pipefail
cd "$(git rev-parse --show-toplevel)" || exit 2
case "${CI:-false}:${GITHUB_ACTIONS:-false}" in true:*|*:true) echo 'Release tests run locally, outside CI.' >&2; exit 2;; esac
git fetch -q origin || { echo "Cannot fetch origin: the gate compares with the current origin/next." >&2; exit 2; }
quick=()
case "$#:${1:-}" in
  0:) label='Release test'
      # next before the cut, or the release branch after it; HEAD must be that branch as pushed, with nothing local
      branch=$(git symbolic-ref --short -q HEAD || true)
      case "$branch" in next|release/*) ;; *) branch= ;; esac
      if [ -z "$branch" ] || ! git rev-parse -q --verify "origin/$branch" >/dev/null ||
         [ "$(git rev-parse HEAD)" != "$(git rev-parse "origin/$branch")" ] || ! git diff --quiet HEAD -- ||
         [ -n "$(git ls-files --others --exclude-standard -- tests/release scripts changes ForeverAuctionatorLedger playground)" ]; then
        echo 'Run the release gate on next or a release/ branch, clean and equal to origin. Use --quick for development.' >&2; exit 2
      fi
      label="Release test ($branch)" ;;
  1:--quick) quick=(--quick); label='Diagnostic (quick matrix)' ;;
  *) echo 'Usage: scripts/release-test.sh [--quick]' >&2; exit 2 ;;
esac
for cmd in lua5.1 luajit; do command -v "$cmd" >/dev/null || { echo "Missing $cmd" >&2; exit 2; }; done
umask 077
mkdir -p .release-test || exit 2
out=$(mktemp -d ".release-test/$(date +%Y%m%d-%H%M%S)-XXXXXX") || exit 2
summary="$out/summary.md"
printf '# %s\n\nCommit: %s\n\n' "$label" "$(git rev-parse HEAD)" > "$summary"
failed=0
step() {
  local name=$1 start=$SECONDS rc; shift
  printf '== %s\n' "$name" | tee -a "$out/steps.log"
  "$@" >> "$out/steps.log" 2>&1; rc=$?
  if [ "$rc" = 0 ]; then printf -- '- PASS'; else failed=1; printf -- '- FAIL'; fi >> "$summary"
  printf ' %s (%ds)\n' "$name" "$((SECONDS-start))" >> "$summary"
  return "$rc"
}
# CI's Tests job (offline tests on both engines, UI smoke on both, layout in every locale) passed on HEAD or a parent
# with HEAD's exact files: a pull request head that already held next, merged into it. The gate then skips those.
ci_covered() {
  local tree c
  tree=$(git rev-parse 'HEAD^{tree}')
  for c in $(git rev-list --no-walk HEAD 'HEAD^@'); do
    [ "$(git rev-parse "$c^{tree}")" = "$tree" ] || continue
    [ "$(gh api "repos/{owner}/{repo}/commits/$c/check-runs?check_name=Tests" \
      -q '[.check_runs[] | select(.conclusion == "success")] | length' 2>/dev/null)" = 1 ] && { ci_commit=$c; return 0; }
  done
  return 1
}
step 'Changelog coverage' lua5.1 tests/release/run.lua --coverage || { cat "$out/steps.log" >&2; exit 1; }
step 'Changelog format' scripts/changelog.sh check
if [ ${#quick[@]} -eq 0 ] && command -v gh >/dev/null && ci_covered; then
  printf -- '- SKIP offline tests, UI smoke and layout: CI Tests passed on %s, the same files\n' "${ci_commit:0:8}" >> "$summary"
  ci=1
else
  ci=
  step "Offline tests (lua5.1 and luajit)" env LUA="lua5.1 luajit" scripts/test.sh
fi
# The long run on Lua 5.1, the game's engine; LuaJIT runs the offline tests and UI smoke above and in CI.
step "Player journeys, sweep, tours, random play and soak (lua5.1)" lua5.1 tests/release/run.lua \
  ${quick[@]+"${quick[@]}"} --lua lua5.1 --out "$out/engine-lua5.1"
if [ -z "$ci" ]; then
  step 'UI smoke' lua5.1 tests/ui_smoke.lua
  for loc in enUS esES ruRU zhCN zhTW; do
    step "Layout ($loc)" env FAL_LOCALE="$loc" lua5.1 scripts/real_smoke.lua --layout-only
  done
fi
# an account with 24 alts (FAL-639): every character list scrolls, folds or counts the rest, none runs over. CI's layout
# job runs the default characters only, so this runs even when CI's Tests passed on the same files.
step 'Layout (24 alts)' env FAL_ALTS=24 lua5.1 scripts/real_smoke.lua --layout-only
step 'Auctionator integration (when linked)' lua5.1 scripts/addons_smoke.lua
if [ -n "${FAL_SAVES:-}" ] || [ -d playground/data/real ]; then
  step 'Local SavedVariables smoke' lua5.1 scripts/real_smoke.lua
else
  echo '- SKIP local SavedVariables (not supplied)' >> "$summary"
fi

browser() (
  local session="fal-release-$$" fifo="$out/http-ready" port greeting server
  mkdir "$out/browser" && mkfifo "$fifo" || return 1
  python3 -u playground/serve.py 0 > "$fifo" 2> "$out/http.log" & server=$!
  trap 'kill "$server" 2>/dev/null; wait "$server" 2>/dev/null; playwright-cli -s="$session" close >/dev/null 2>&1; rm -f "$fifo"' EXIT
  trap 'exit 130' INT TERM
  IFS= read -r greeting < "$fifo" || return 1
  [[ $greeting =~ port\ ([0-9]+) ]] || return 1; port=${BASH_REMATCH[1]}
  playwright-cli -s="$session" open "http://127.0.0.1:$port/playground/#$PWD/$out/browser" || return 1
  playwright-cli -s="$session" --raw run-code --filename=tests/release/browser.js > "$out/browser.json" || return 1
  python3 - "$out/browser.json" <<'PY'
import json, sys
with open(sys.argv[1]) as f: report = json.load(f)
print(f"{report['shots']} screenshots, {report['errors']} errors, {report['warns']} missing-API warnings")
sys.exit(0 if report['errors'] == 0 and report['shots'] > 0 and len(report['skins']) == 5 and
         all(s['status'].startswith('Running') and not s['errors'] for s in report['skins']) else 1)
PY
)
if [ "${FAL_BROWSER:-}" != 1 ]; then
  echo '- SKIP browser playground (FAL_BROWSER=1 runs it)' >> "$summary"
elif command -v playwright-cli >/dev/null && command -v python3 >/dev/null; then
  step 'Browser playground' browser
else
  echo '- SKIP browser playground (requires playwright-cli and python3)' >> "$summary"
fi
printf '\nReports and logs: %s\n' "$out" >> "$summary"
cat "$summary"
exit "$failed"
