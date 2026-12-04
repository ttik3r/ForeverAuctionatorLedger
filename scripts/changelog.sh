#!/usr/bin/env bash
# Changelog fragments (changes/*.md) and CHANGELOG.md; the format is in changes/README.md.
# Usage:
#   scripts/changelog.sh add <players|contributors> [--name <slug>] --text "<entry>"
#   scripts/changelog.sh check            every fragment is valid; CHANGELOG.md has no Unreleased section
#   scripts/changelog.sh show             the next release's entries, as CHANGELOG.md will have them
#   scripts/changelog.sh build <version>  release only: adds the entries to CHANGELOG.md, deletes the fragments
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
DIR=changes
LOG=CHANGELOG.md
SECTIONS=(players contributors)

die() { echo "error: $*" >&2; exit 1; }
valid_section() { case "${1:-}" in players|contributors) return 0 ;; esac; return 1; }
title() { case "$1" in players) echo "For players" ;; contributors) echo "For contributors" ;; esac; }
fragments() { find "$DIR" -maxdepth 1 -type f -name '*.md' ! -name README.md 2>/dev/null | LC_ALL=C sort; }
# The section named in the front matter (between the first two --- lines), or nothing.
section_of() { awk 'NR == 1 && $0 != "---" { exit } NR > 1 && $0 == "---" { exit } NR > 1 && /^section:/ { sub(/^section:[ \t]*/, ""); sub(/[ \t]*$/, ""); print }' "$1"; }
# The entry: everything after the front matter, without leading blank lines.
body_of() { awk 'n >= 2 { print; next } $0 == "---" { n++ }' "$1" | sed '/./,$!d'; }

check() {
  local bad=0 f b count=0
  while IFS= read -r f; do
    count=$((count + 1))
    if ! valid_section "$(section_of "$f")"; then
      echo "$f: front matter needs 'section: players' or 'section: contributors'" >&2; bad=1; continue
    fi
    b=$(body_of "$f")
    case "$b" in "- "*) ;; *) echo "$f: the entry is one list item starting with '- '" >&2; bad=1; continue ;; esac
    [ "$(printf '%s\n' "$b" | grep -c '^- ')" -eq 1 ] || { echo "$f: one list item per fragment" >&2; bad=1; }
  done < <(fragments)
  if [ -f "$LOG" ] && grep -qi '^## Unreleased' "$LOG"; then
    echo "$LOG: no Unreleased section; entries go in $DIR/ as fragments" >&2; bad=1
  fi
  [ "$bad" -eq 0 ] || exit 1
  echo "$count fragment(s) OK"
}

# The entries grouped by section, each under its ### heading.
render() {
  local s f first
  for s in "${SECTIONS[@]}"; do
    first=1
    while IFS= read -r f; do
      [ "$(section_of "$f")" = "$s" ] || continue
      if [ "$first" -eq 1 ]; then printf '\n### %s\n\n' "$(title "$s")"; first=0; fi
      printf '%s\n' "$(body_of "$f")"
    done < <(fragments)
  done
}

add() {
  local s=${1:-} name="" text=""
  valid_section "$s" || die 'usage: add <players|contributors> [--name <slug>] --text "..."'
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --name) name=${2:-}; shift 2 ;;
      --text) text=${2:-}; shift 2 ;;
      *) die "unknown option: $1" ;;
    esac
  done
  [ -n "$text" ] || die "--text is required"
  [ -n "$name" ] || name=$(printf '%s' "$text" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | cut -c1-40 | sed 's/^-*//; s/-*$//')
  [[ "$name" =~ ^[a-z0-9][a-z0-9.-]*$ ]] || die "--name: lowercase letters, digits, dots and dashes"
  local f="$DIR/$name.md"
  [ ! -e "$f" ] || die "$f exists; pick another --name"
  mkdir -p "$DIR"
  {
    printf -- '---\nsection: %s\n---\n' "$s"
    printf '%s\n' "$text" | fold -s -w 76 | sed 's/ *$//' | awk 'NR == 1 { print "- " $0; next } { print "  " $0 }'
  } > "$f"
  echo "wrote $f"
}

build() {
  local v=${1:-}
  [ -n "$v" ] || die "usage: build <version>"
  check > /dev/null
  [ -n "$(fragments)" ] || die "no fragments in $DIR/"
  [ -f "$LOG" ] || die "$LOG missing"
  ! grep -q "^## $v " "$LOG" || die "$LOG already has $v"
  local tmp
  tmp=$(mktemp)
  # The new release goes above the newest one, or at the end when there is none yet.
  ENTRY="$(printf '## %s (%s)\n' "$v" "$(date +%Y-%m-%d)"; render)" awk '
    !done && /^## / { print ENVIRON["ENTRY"]; print ""; done = 1 }
    { print }
    END { if (!done) { print ""; print ENVIRON["ENTRY"] } }' "$LOG" > "$tmp"
  mv "$tmp" "$LOG"
  fragments | while IFS= read -r f; do rm -- "$f"; done
  echo "$LOG: added $v; fragments removed"
}

cmd=${1:-}
[ $# -gt 0 ] && shift
case "$cmd" in
  add) add "$@" ;;
  check) check ;;
  show) render | sed '1{/^$/d;}' ;;
  build) build "$@" ;;
  *) sed -n '2,7p' "$0"; exit 2 ;;
esac
