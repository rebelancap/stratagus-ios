#!/usr/bin/env bash
# Set the standard fork workflow remotes on each upstream clone:
#   upstream -> Wargus (read-only, where you FETCH future fixes)
#   origin   -> your fork via SSH (where you PUSH the ios-port branch)
# Idempotent: safe to re-run.
set -u
ROOT="$HOME/dev/stratagus-ios"
USER_GH="austinarchibald"

setup() {
  dir="$1"; fork="$2"
  echo "===== $dir ====="
  cd "$ROOT/$dir" || { echo "  cd failed"; return; }
  cur=$(git remote get-url origin 2>/dev/null || true)
  if printf '%s' "$cur" | grep -qi 'Wargus'; then
    git remote rename origin upstream
    echo "  renamed origin(Wargus) -> upstream"
  fi
  if ! git remote get-url upstream >/dev/null 2>&1; then
    # ensure an upstream exists even if it was already renamed differently
    git remote add upstream "$cur" 2>/dev/null || true
  fi
  if git remote get-url origin >/dev/null 2>&1; then
    git remote set-url origin "git@github.com:${USER_GH}/${fork}.git"
  else
    git remote add origin "git@github.com:${USER_GH}/${fork}.git"
  fi
  echo "  remotes now:"; git remote -v | sed 's/^/    /'
  echo
}

setup "engine"               "stratagus"
setup "engine/third-party"   "dependencies"
setup "wargus-src"           "wargus"
echo "=== done ==="
