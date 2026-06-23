#!/usr/bin/env bash
#
# build_wartool_ios.sh - cross-compile the Wargus data extractor (wartool) and
# its StormLib (MPQ reader) dependency for iOS, so Warcraft II data can be
# extracted on-device (no Mac needed).
#
#   Stage 1: StormLib            -> libstorm.a
#   Stage 2: wartool (+pud/xmi2mid/rip-music stub) -> libwartool.a  (calls wartoolMain)
#
# Both stages reuse the engine's already-built libpng16.a/libz; wartool links
# libstorm.a + libpng16.a + the iOS SDK's libz/libbz2 in the app.
#
# Usage: scripts/build_wartool_ios.sh [SLICE ...]      (default: SIMULATORARM64 OS64)
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

WARGUS="$ROOT/wargus-src"
ENGINE="$ROOT/engine"
TOOLCHAIN="$ROOT/third_party/ios-cmake/ios.toolchain.cmake"
CMAKE="${CMAKE:-/opt/homebrew/bin/cmake}"
DEPLOYMENT_TARGET="${DEPLOYMENT_TARGET:-15.0}"

PNG_INCLUDE_SRC="$ENGINE/third-party/SDL_image/external/libpng"

# Detached/osascript runs use a minimal PATH; ensure cmake (and its -E copy) resolve.
export PATH="$(dirname "$CMAKE"):$PATH"

SLICES=("${@:-SIMULATORARM64 OS64}")
SLICES=(${SLICES[@]})

for SLICE in "${SLICES[@]}"; do
  OUT="$ROOT/build/wartool-libs/$SLICE"
  mkdir -p "$OUT"
  PNG_INCLUDE_GEN="$ROOT/build/ios-$SLICE/png/src/png-build"

  # Common cmake args (array preserves the space in "Unix Makefiles").
  CA=(
    -G "Unix Makefiles"
    -DCMAKE_BUILD_TYPE=Release
    -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN"
    -DPLATFORM="$SLICE"
    -DDEPLOYMENT_TARGET="$DEPLOYMENT_TARGET"
    -DENABLE_BITCODE=OFF
    -DENABLE_ARC=OFF
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5
  )

  # ---- Stage 1: StormLib -------------------------------------------------
  echo "==> [$SLICE] Building StormLib"
  SB="$ROOT/build/wartool-$SLICE/StormLib"
  "$CMAKE" -S "$WARGUS/StormLib" -B "$SB" "${CA[@]}" \
    -DBUILD_SHARED_LIBS=OFF -DSTORM_BUILD_TESTS=OFF -DSTORM_SKIP_INSTALL=ON
  "$CMAKE" --build "$SB" -j"$(sysctl -n hw.ncpu)"
  find "$SB" -name 'libstorm.a' -exec cp {} "$OUT/" \;

  # ---- Stage 2: wartool --------------------------------------------------
  echo "==> [$SLICE] Building wartool (libwartool.a)"
  if [ ! -f "$PNG_INCLUDE_GEN/pnglibconf.h" ]; then
    echo "   WARNING: $PNG_INCLUDE_GEN/pnglibconf.h not found."
    echo "            Run scripts/build_ios.sh $SLICE first (engine/libpng build)."
  fi
  WB="$ROOT/build/wartool-$SLICE/wartool"
  "$CMAKE" -S "$ROOT/tools/wartool-ios" -B "$WB" "${CA[@]}" \
    -DWARGUS_SRC="$WARGUS" \
    -DENGINE_SRC="$ENGINE" \
    -DPNG_INCLUDE_SRC="$PNG_INCLUDE_SRC" \
    -DPNG_INCLUDE_GEN="$PNG_INCLUDE_GEN"
  "$CMAKE" --build "$WB" -j"$(sysctl -n hw.ncpu)"
  find "$WB" -name 'libwartool.a' -exec cp {} "$OUT/" \;

  echo "==> [$SLICE] done:"
  ls -la "$OUT"/libstorm.a "$OUT"/libwartool.a 2>/dev/null || echo "   (missing libs!)"
done

echo "==> All slices done. Libs under build/wartool-libs/<slice>/"
