#!/usr/bin/env bash
# Checkpoint the iOS-port patches inside the three upstream clones onto a
# dedicated `ios-port` branch each. Safe + reversible. Does NOT touch the
# (non-git) top-level project. Only stages already-tracked modifications.
set -u
ROOT="$HOME/dev/stratagus-ios"

EMAIL=$(git -C "$ROOT/engine" config user.email 2>/dev/null || true)
NAME=$(git -C "$ROOT/engine" config user.name 2>/dev/null || true)
if [ -z "$EMAIL" ] || [ -z "$NAME" ]; then
  echo "NO_GIT_IDENTITY (user.name='$NAME' user.email='$EMAIL')"
  exit 0
fi
echo "identity: $NAME <$EMAIL>"
echo

commit_repo() {
  dir="$1"; msg="$2"
  echo "===== $dir ====="
  cd "$ROOT/$dir" || { echo "cd failed"; return; }
  if git rev-parse --verify ios-port >/dev/null 2>&1; then
    git checkout ios-port >/dev/null 2>&1
  else
    git checkout -b ios-port >/dev/null 2>&1
  fi
  printf 'branch now: '; git rev-parse --abbrev-ref HEAD
  git add -u
  if git diff --cached --quiet; then
    echo "(nothing staged - skipping)"
  else
    echo "staged files:"; git diff --cached --name-only | sed 's/^/  /'
    git commit -q -m "$msg" && echo "committed: $(git log --oneline -1)"
  fi
  echo
}

commit_repo "engine/third-party" "iOS port: cross-compile fixes (SDL/SDL_image/zlib/lua) and on-screen keyboard SDL patches"
commit_repo "engine" "iOS port: touch input, on-screen keyboard show/dismiss/auto-lift, non-blocking bounded TCP connect, single-player desync side-effect gating, iOS user dir, build fixes"
commit_repo "wargus-src" "iOS port: wartool on-device extraction"

echo "=== done ==="
