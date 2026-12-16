#!/usr/bin/env bash
# Changelog fragments (changes/*.md) and CHANGELOG.md; the format is in changes/README.md.
# Usage:
#   scripts/changelog.sh add <section> [--name <slug>] --subject "<bold subject>" [--text "<the rest>"]
#                                         section: added, changed, fixed, removed or contributors
#   scripts/changelog.sh check            every fragment is valid; CHANGELOG.md has no Unreleased section
#   scripts/changelog.sh show             the next release's entries, as CHANGELOG.md will have them
#   scripts/changelog.sh notes [version]  a release's entries (the next one's without a version) for the GitHub
#                                         release: subjects only, in a collapsed block (docs/release-notes.md)
#   scripts/changelog.sh whatsnew         prints the in-game What's new table CHANGELOG.md gives (check compares it)
#   scripts/changelog.sh build <version>  release only: adds the entries to CHANGELOG.md, writes the What's new table,
#                                         deletes the fragments
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
DIR=changes
LOG=${FAL_CHANGELOG:-CHANGELOG.md} # FAL_CHANGELOG: another file, for tests (tests/whatsnew_gen.lua)
WHATSNEW=ForeverAuctionatorLedger/Source/Core/WhatsNew.lua
WHATSNEW_MAX=${FAL_WHATSNEW_MAX:-10} # releases with player entries the game keeps (FAL_WHATSNEW_MAX: for tests)
SECTIONS=(added changed fixed removed contributors) # in the order a release lists them
# A subject ending a sentence: punctuation, maybe inside a closing bracket, quote or code span ("(see Plan.)").
ENDS_SENTENCE='[.,:;!?][)"`]*$'

die() { echo "error: $*" >&2; exit 1; }
valid_section() { case "${1:-}" in added|changed|fixed|removed|contributors) return 0 ;; esac; return 1; }
title() {
  case "$1" in
    added) echo "Added" ;; changed) echo "Changed" ;; fixed) echo "Fixed" ;; removed) echo "Removed" ;;
    contributors) echo "For contributors" ;;
  esac
}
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
      echo "$f: front matter needs 'section:' and one of: ${SECTIONS[*]}" >&2; bad=1; continue
    fi
    b=$(body_of "$f")
    case "$b" in "- "*) ;; *) echo "$f: the entry is one list item starting with '- '" >&2; bad=1; continue ;; esac
    [ "$(printf '%s\n' "$b" | grep -c '^- ')" -eq 1 ] || { echo "$f: one list item per fragment" >&2; bad=1; }
    printf '%s\n' "$b" | sed 1d | grep -qv '^  [^ ]' &&
      { echo "$f: one paragraph: each line after the first is indented two spaces, no blank lines" >&2; bad=1; }
    local one subject rest
    one=$(printf '%s' "$b" | tr '\n' ' ' | tr -s ' ')
    if [[ "$one" =~ ^-\ \*\*([^*]+)\*\*(.*)$ ]]; then
      subject=${BASH_REMATCH[1]} rest=${BASH_REMATCH[2]# }
      # In game the bold goes, so "**New thing** The rest" would read "New thing The rest".
      [[ ( -z "$rest" || "$rest" =~ ^[A-Z] ) && ! "$subject" =~ $ENDS_SENTENCE ]] &&
        { echo "$f: end the subject with punctuation ('**Subject.**') unless the sentence goes on after it" >&2; bad=1; }
    else
      echo "$f: the entry starts with its subject in bold: '- **Subject.** The rest.'" >&2; bad=1
    fi
  done < <(fragments)
  if [ -f "$LOG" ] && grep -qi '^## Unreleased' "$LOG"; then
    echo "$LOG: no Unreleased section; entries go in $DIR/ as fragments" >&2; bad=1
  fi
  if [ -f "$LOG" ] && grep '^### ' "$LOG" | grep -qvE '^### (Added|Changed|Fixed|Removed|For contributors)$'; then
    echo "$LOG: group headings are Added, Changed, Fixed, Removed and For contributors; rename:" >&2
    grep -n '^### ' "$LOG" | grep -vE ':### (Added|Changed|Fixed|Removed|For contributors)$' >&2; bad=1
  fi
  if [ -f "$LOG" ] && ! whatsnew | cmp -s - "$WHATSNEW"; then
    echo "$WHATSNEW: out of date with $LOG; run scripts/changelog.sh whatsnew > $WHATSNEW" >&2; bad=1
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

# The in-game What's new table (A.WhatsNew, read by Core/Help.lua): the player entries (Added, Changed, Fixed and
# Removed) of the newest WHATSNEW_MAX releases that have any, in CHANGELOG.md, newest first, as plain text (no
# backticks, bold or link targets). Each entry is { group = "added"..., subject = its bold start, text = the rest }.
# A release with contributor entries only is left out.
whatsnew() {
  printf '%s\n' "-- What's new in each release, for the What's new window and Help > What's new (Core/Help.lua)." \
    '-- Generated by scripts/changelog.sh from the player entries of CHANGELOG.md: do not edit by hand.' \
    'local A = AHLedger' 'A.WhatsNew = {'
  if [ -f "$LOG" ]; then
    awk -v max="$WHATSNEW_MAX" '
      function plain(s,   out, link, i, c) {
        gsub(/`/, "", s); gsub(/\*\*/, "", s)
        out = ""
        while (match(s, /\[[^]]*\]\([^)]*\)/)) {
          link = substr(s, RSTART + 1, RLENGTH - 1); sub(/\]\(.*$/, "", link)
          out = out substr(s, 1, RSTART - 1) link; s = substr(s, RSTART + RLENGTH)
        }
        s = out s; out = ""
        for (i = 1; i <= length(s); i++) { # Lua string escapes, char by char: awks differ on backslashes in gsub
          c = substr(s, i, 1)
          out = out ((c == "\\" || c == "\"") ? "\\" c : c)
        }
        return out
      }
      function flush(   subject, rest) {
        if (item == "") return
        if (!open) {
          if (++shown > max) { item = ""; exit }
          printf "  { version = \"%s\", date = \"%s\", items = {\n", ver, day; open = 1
        }
        subject = item; rest = ""
        if (match(item, /^\*\*[^*]+\*\*/)) {
          subject = substr(item, 3, RLENGTH - 4); rest = substr(item, RLENGTH + 1); sub(/^ +/, "", rest)
        }
        printf "    { group = \"%s\", subject = \"%s\", text = \"%s\" },\n", group, plain(subject), plain(rest); item = ""
      }
      function closeRelease() { flush(); if (open) { print "  } },"; open = 0 } }
      /^## / {
        closeRelease(); players = 0
        ver = $2; day = $3; gsub(/[()]/, "", day); next
      }
      /^### / { flush(); players = ($0 ~ /^### (Added|Changed|Fixed|Removed)$/); group = tolower($2); next }
      !players { next }
      /^- / { flush(); item = substr($0, 3); next }
      /^ +[^ ]/ && item != "" { s = $0; sub(/^ +/, "", s); item = item " " s; next }
      { flush() }
      END { closeRelease() }' "$LOG"
  fi
  printf '}\n'
}

# A release's section of CHANGELOG.md (the next release's entries without a version) for the GitHub release: an intro
# paragraph first, one line, then a collapsed "All N changes" block with the emoji group headings and each entry cut
# to its bold subject. The bold top line and the highlights above it are written by hand (docs/release-notes.md).
notes() {
  local v=${1:-}
  if [ -n "$v" ]; then
    [ -f "$LOG" ] || die "$LOG missing"
    awk -v v="$v" 'index($0, "## " v " ") == 1 { f = 1; next } /^## / && f { exit } f' "$LOG"
  else
    render
  fi | awk '
    function flush() { if (buf != "") print buf; buf = "" }
    /^$/ || /^#/ { flush(); print; next }
    /^ +[^ ]/ && buf != "" { s = $0; sub(/^ +/, "", s); buf = buf " " s; next }
    /^- / || buf ~ /^- / { flush(); buf = $0; next }
    { buf = (buf == "") ? $0 : buf " " $0 }
    END { flush() }' |
    sed -e 's/^### Added$/### 🌱 Added/' -e 's/^### Changed$/### ⚙️ Changed/' -e 's/^### Fixed$/### 🐛 Fixed/' \
      -e 's/^### Removed$/### 🔥 Removed/' -e 's/^### For contributors$/### 🔧 For contributors/' |
    awk '
      !list && /^$/ { next }
      !list && !/^#/ && !/^- / { print; intro = 1; next }
      { list = 1 }
      /^- \*\*/ && match($0, /^- \*\*[^*]+\*\*/) { $0 = substr($0, 1, RLENGTH) }
      /^- / { n++ }
      { out = out $0 "\n" }
      END {
        if (!n) exit
        sub(/\n+$/, "\n", out)
        if (intro) print ""
        summary = (n == 1) ? "1 change" : ("All " n " changes")
        printf "<details><summary>%s</summary>\n\n%s\n</details>\n", summary, out
      }'
}

add() {
  local s=${1:-} name="" subject="" text=""
  valid_section "$s" || die 'usage: add <added|changed|fixed|removed|contributors> [--name <slug>] --subject "..." [--text "..."]'
  shift
  while [ $# -gt 0 ]; do
    case "$1" in
      --name) name=${2:-}; shift 2 ;;
      --subject) subject=${2:-}; shift 2 ;;
      --text) text=${2:-}; shift 2 ;;
      *) die "unknown option: $1" ;;
    esac
  done
  [ -n "$subject" ] || die "--subject is required"
  # A subject the text does not carry on in lower case ends its own sentence (check asks for it).
  [[ ( -z "$text" || "$text" =~ ^[A-Z] ) && ! "$subject" =~ $ENDS_SENTENCE ]] && subject="$subject."
  [ -n "$name" ] || name=$(printf '%s' "$subject" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | cut -c1-40 | sed 's/^-*//; s/-*$//')
  [[ "$name" =~ ^[a-z0-9][a-z0-9.-]*$ ]] || die "--name: lowercase letters, digits, dots and dashes"
  local f="$DIR/$name.md"
  [ ! -e "$f" ] || die "$f exists; pick another --name"
  mkdir -p "$DIR"
  {
    printf -- '---\nsection: %s\n---\n' "$s"
    printf '**%s** %s\n' "$subject" "$text" | sed 's/ *$//' | fold -s -w 76 | sed 's/ *$//' |
      awk 'NR == 1 { print "- " $0; next } { print "  " $0 }'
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
  whatsnew > "$WHATSNEW"
  fragments | while IFS= read -r f; do rm -- "$f"; done
  echo "$LOG: added $v; $WHATSNEW written; fragments removed"
}

cmd=${1:-}
[ $# -gt 0 ] && shift
case "$cmd" in
  add) add "$@" ;;
  check) check ;;
  show) render | sed '1{/^$/d;}' ;;
  notes) notes "$@" ;;
  whatsnew) whatsnew ;;
  build) build "$@" ;;
  *) sed -n '2,12p' "$0"; exit 2 ;;
esac
