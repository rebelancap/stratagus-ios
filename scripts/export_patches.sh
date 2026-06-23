#!/usr/bin/env bash
# Regenerate patches/*.patch from the current submodule working trees
# (diff against each submodule's pinned HEAD). Run after editing engine /
# SDL / wargus C++ to capture your changes back into the repo's patches.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

git -C "$ROOT/engine"             diff -- . ':(exclude)third-party' > "$ROOT/patches/engine.patch"
git -C "$ROOT/engine/third-party" diff                              > "$ROOT/patches/third-party.patch"
git -C "$ROOT/wargus-src"         diff                              > "$ROOT/patches/wargus-src.patch"
echo "[export] wrote patches/{engine,third-party,wargus-src}.patch"
wc -l "$ROOT/patches/"*.patch
