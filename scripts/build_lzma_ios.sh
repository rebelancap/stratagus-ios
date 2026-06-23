#!/usr/bin/env bash
# build_lzma_ios.sh - cross-compile liblzma (xz) for iOS as a static lib.
# Dependency for the on-device GOG (Inno Setup) unpacker, innoextract.
# Usage: scripts/build_lzma_ios.sh [SLICE ...]   (default: SIMULATORARM64 OS64)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
CMAKE="${CMAKE:-/opt/homebrew/bin/cmake}"
export PATH="$(dirname "$CMAKE"):$PATH"
TOOLCHAIN="$ROOT/third_party/ios-cmake/ios.toolchain.cmake"

SLICES=("${@:-SIMULATORARM64 OS64}")
SLICES=(${SLICES[@]})

for SLICE in "${SLICES[@]}"; do
  echo "==> Building liblzma for $SLICE"
  B="$ROOT/build/lzma-$SLICE"
  OUT="$ROOT/build/lzma-libs/$SLICE"
  mkdir -p "$OUT"
  CA=(
    -G "Unix Makefiles"
    -DCMAKE_BUILD_TYPE=Release
    -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN"
    -DPLATFORM="$SLICE"
    -DDEPLOYMENT_TARGET=15.0
    -DENABLE_BITCODE=OFF
    -DENABLE_ARC=OFF
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5
    -DBUILD_SHARED_LIBS=OFF
    -DXZ_NLS=OFF
    -DXZ_TOOL_XZ=OFF
    -DXZ_TOOL_XZDEC=OFF
    -DXZ_TOOL_LZMADEC=OFF
    -DXZ_TOOL_LZMAINFO=OFF
    -DXZ_TOOL_SCRIPTS=OFF
  )
  "$CMAKE" -S "$ROOT/third_party/xz" -B "$B" "${CA[@]}"
  "$CMAKE" --build "$B" --target liblzma -j"$(sysctl -n hw.ncpu)"
  find "$B" -name 'liblzma.a' -exec cp {} "$OUT/" \;
  echo "==> $SLICE done:"; ls -la "$OUT"/liblzma.a 2>/dev/null || echo "  (missing!)"
done
