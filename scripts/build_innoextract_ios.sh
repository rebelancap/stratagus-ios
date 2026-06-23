#!/usr/bin/env bash
# build_innoextract_ios.sh - cross-compile dscharrer/innoextract as a static lib
# (libinnoextract.a) for iOS, callable in-process via innoextractMain(). Mirrors
# build_wartool_ios.sh. Prereqs (same slice): build_boost_ios.sh + build_lzma_ios.sh.
#
# Usage: scripts/build_innoextract_ios.sh [SLICE ...]      (default: SIMULATORARM64 OS64)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
CMAKE="${CMAKE:-/opt/homebrew/bin/cmake}"
export PATH="$(dirname "$CMAKE"):$PATH"
TOOLCHAIN="$ROOT/third_party/ios-cmake/ios.toolchain.cmake"
INNO_SRC="$ROOT/third_party/innoextract"
LZMA_INC="$ROOT/third_party/xz/src/liblzma/api"

SLICES=("${@:-SIMULATORARM64 OS64}")
SLICES=(${SLICES[@]})

for SLICE in "${SLICES[@]}"; do
  echo "============================================================"
  echo "==> [$SLICE] Building innoextract (libinnoextract.a)"
  echo "============================================================"
  BOOST_INC="$ROOT/build/boost-install/$SLICE/include"
  [ -d "$BOOST_INC" ] || { echo "ERROR: missing Boost for $SLICE ($BOOST_INC). Run scripts/build_boost_ios.sh $SLICE first."; exit 1; }
  [ -f "$ROOT/build/lzma-libs/$SLICE/liblzma.a" ] || echo "  NOTE: liblzma.a for $SLICE not found yet (needed to LINK the app, not to build this lib)."

  B="$ROOT/build/innoextract-$SLICE"
  OUT="$ROOT/build/innoextract-libs/$SLICE"
  mkdir -p "$OUT"

  "$CMAKE" -S "$ROOT/tools/innoextract-ios" -B "$B" -G "Unix Makefiles" \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
    -DPLATFORM="$SLICE" \
    -DDEPLOYMENT_TARGET=15.0 \
    -DENABLE_BITCODE=OFF \
    -DENABLE_ARC=OFF \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DINNO_SRC="$INNO_SRC" \
    -DBOOST_INC="$BOOST_INC" \
    -DLZMA_INC="$LZMA_INC"

  "$CMAKE" --build "$B" --target innoextract -j"$(sysctl -n hw.ncpu)"
  find "$B" -name 'libinnoextract.a' -exec cp {} "$OUT/" \;
  echo "==> [$SLICE] done:"; ls -la "$OUT"/libinnoextract.a 2>/dev/null || echo "  (missing!)"
done
echo "==> innoextract libs under build/innoextract-libs/<slice>/"
