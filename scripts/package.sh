#!/usr/bin/env bash
# Build dist/AuctionatorGoblin-vX.Y.Z-forever.zip from git HEAD: the addon folder and the old-saves stub folder.
# Usage: scripts/package.sh [--version X.Y.Z] [--skip-tests] [--allow-dirty]
set -euo pipefail

ADDON=AuctionatorGoblin
STUB=ForeverAuctionatorLedger # rename-agb: keep (the old-saves stub folder, Core/Rename.lua)
VERSION=""; SKIP_TESTS=0; ALLOW_DIRTY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --version) VERSION="${2:-}"; shift 2 ;;
    --skip-tests) SKIP_TESTS=1; shift ;;
    --allow-dirty) ALLOW_DIRTY=1; shift ;;
    -h|--help) sed -n '2,3p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

cd "$(git rev-parse --show-toplevel)"
TOC="$ADDON/$ADDON.toc"
[ -f "$TOC" ] || { echo "missing $TOC" >&2; exit 1; }

# Version: --version wins; otherwise the toc.
TOC_VERSION=$(sed -n 's/^##[[:space:]]*Version:[[:space:]]*//p' "$TOC" | tr -d '\r' | head -n1)
case "$TOC_VERSION" in ""|@*|*project-version*|0.0.0-dev) TOC_VERSION="" ;; esac
[ -n "$VERSION" ] || VERSION="$TOC_VERSION"
if [ -z "$VERSION" ]; then
  echo "error: no usable '## Version:' in $TOC; pass --version X.Y.Z" >&2; exit 1
fi
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-.][0-9A-Za-z.]+)?$ ]] || { echo "error: bad version '$VERSION'" >&2; exit 1; }
if [ -n "$TOC_VERSION" ] && [ "$TOC_VERSION" != "$VERSION" ]; then
  echo "warning: --version $VERSION differs from toc Version $TOC_VERSION" >&2
fi

if [ -n "$(git status --porcelain)" ]; then
  if [ "$ALLOW_DIRTY" -eq 1 ]; then
    echo "warning: working tree is dirty; only committed files (HEAD) are packaged" >&2
  else
    echo "error: working tree is dirty (use --allow-dirty to package HEAD anyway)" >&2
    git status --short >&2
    exit 1
  fi
fi

if [ "$SKIP_TESTS" -eq 0 ]; then
  scripts/test.sh tests/run.lua tests/ui_smoke.lua tests/ui_layout.lua || exit 1
fi

STAGE=$(mktemp -d)
CHECK=$(mktemp -d)
trap 'rm -rf "$STAGE" "$CHECK"' EXIT
mkdir -p "$STAGE/$ADDON" "$STAGE/$STUB"
# Only the addon folder from HEAD; dotfiles, backups and docs/images are dropped.
git archive --format=tar "HEAD:$ADDON" | tar -x -C "$STAGE/$ADDON" \
  --exclude='.*' --exclude='*.bak' --exclude='*.orig' --exclude='*~' \
  --exclude='*.md' --exclude='*.png' --exclude='*.jpg' --exclude='*.psd'
# The stub folder (.toc and Bindings.xml) carries the old saves and key bindings over (AGB-709).
git archive --format=tar "HEAD:$STUB" | tar -x -C "$STAGE/$STUB"
# Top-level LICENSE, third-party notices and README, if committed.
for f in LICENSE THIRD_PARTY_NOTICES README.md; do
  if git cat-file -e "HEAD:$f" 2>/dev/null; then git show "HEAD:$f" > "$STAGE/$ADDON/$f"; fi
done

mkdir -p dist
OUT="$PWD/dist/$ADDON-v$VERSION-forever.zip"
rm -f "$OUT"
if command -v zip >/dev/null 2>&1; then
  (cd "$STAGE" && zip -qr -X "$OUT" "$ADDON" "$STUB")
else
  python3 -I - "$STAGE" "$ADDON" "$STUB" "$OUT" <<'PY'
import os, sys, zipfile
stage, out = sys.argv[1], sys.argv[-1]
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for folder in sys.argv[2:-1]:
        for root, dirs, files in os.walk(os.path.join(stage, folder)):
            dirs.sort()
            for f in sorted(files):
                p = os.path.join(root, f)
                z.write(p, os.path.relpath(p, stage))
PY
fi

# Verify: the two top-level folders, every toc entry present, Lua syntax.
unzip -q "$OUT" -d "$CHECK"
tops=$(unzip -Z1 "$OUT" | cut -d/ -f1 | sort -u)
[ "$tops" = "$(printf '%s\n%s' "$ADDON" "$STUB" | sort)" ] || { echo "error: zip top level is not just $ADDON/ and $STUB/: $tops" >&2; exit 1; }
fail=0
while IFS= read -r line; do
  line=${line%$'\r'}
  case "$line" in ""|"#"*) continue ;; esac
  rel=${line//\\//}
  if [ ! -f "$CHECK/$ADDON/$rel" ]; then echo "error: toc lists missing file: $rel" >&2; fail=1; fi
done < "$CHECK/$ADDON/$ADDON.toc"
# the stub's .toc lists no code files and its Bindings.xml is there
[ -f "$CHECK/$STUB/$STUB.toc" ] && [ -f "$CHECK/$STUB/Bindings.xml" ] || { echo "error: $STUB/ lacks its .toc or Bindings.xml" >&2; fail=1; }
! grep -qi '\.\(lua\|xml\)[[:space:]]*$' "$CHECK/$STUB/$STUB.toc" || { echo "error: $STUB .toc lists code files" >&2; fail=1; }
while IFS= read -r -d '' lf; do
  luac5.1 -p "$lf" || { echo "error: syntax error in ${lf#$CHECK/}" >&2; fail=1; }
done < <(find "$CHECK" -name '*.lua' -print0)
[ "$fail" -eq 0 ] || exit 1

count=$(unzip -Z1 "$OUT" | grep -vc '/$' || true)
echo "OK: ${OUT#$PWD/} ($count files, $(du -h "$OUT" | cut -f1))"
