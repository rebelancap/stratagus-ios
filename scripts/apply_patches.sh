#!/usr/bin/env bash
# Apply the iOS patches onto the pinned (clean upstream) submodule checkouts.
# Idempotent: resets each submodule's tracked files to its pinned HEAD first,
# then applies the patch. Run automatically by build_ios.sh; safe to run alone.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

apply_one() {
  sub="$1"; patch="$2"
  dir="$ROOT/$sub"; pf="$ROOT/patches/$patch"
  echo "[apply] $sub  <-  patches/$patch"
  if [ ! -f "$pf" ]; then echo "  ! missing $pf"; return 1; fi
  # reset tracked files to the pinned commit so re-applying is clean
  git -C "$dir" checkout -- . 2>/dev/null || true
  if git -C "$dir" apply --3way "$pf"; then
    echo "  ok"
  else
    echo "  ! patch did NOT apply cleanly for $sub"; return 1
  fi
}

rc=0
apply_one "engine"             "engine.patch"        || rc=1
apply_one "engine/third-party" "third-party.patch"   || rc=1
apply_one "wargus-src"         "wargus-src.patch"    || rc=1
apply_one "third_party/innoextract" "innoextract.patch" || rc=1
[ "$rc" -eq 0 ] && echo "[apply] all patches applied" || echo "[apply] FAILED"
exit "$rc"
