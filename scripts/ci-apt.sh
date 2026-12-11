#!/usr/bin/env bash
# CI only: installs Ubuntu packages (lua5.1, luajit) on a GitHub runner.
# Usage: scripts/ci-apt.sh <package>...
# The runner image ships extra apt sources (packages.microsoft.com and others) that the jobs never use; when one of
# them answers 403 or is "no longer signed", apt-get update fails and the job with it. Every source file that names no
# Ubuntu archive (the runner reaches those through /etc/apt/apt-mirrors.txt) is dropped first, and a transient Ubuntu
# mirror error gets two more tries.
set -euo pipefail
[ $# -gt 0 ] || { echo "usage: scripts/ci-apt.sh <package>..." >&2; exit 2; }

ubuntu='apt-mirrors\.txt|(archive|security|ports)\.ubuntu\.com'
for f in /etc/apt/sources.list.d/*; do
  [ -f "$f" ] || continue
  grep -qE "$ubuntu" "$f" || { echo "dropping apt source $f"; sudo rm -f "$f"; }
done

for try in 1 2 3; do
  if sudo apt-get update -q -o Acquire::Retries=3 && sudo apt-get install -y -q --no-install-recommends "$@"; then
    exit 0
  fi
  echo "apt failed (try $try of 3)" >&2
  [ "$try" = 3 ] || sleep $((try * 10))
done
exit 1
