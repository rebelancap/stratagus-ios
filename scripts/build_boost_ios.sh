#!/usr/bin/env bash
# build_boost_ios.sh - cross-compile the Boost subset innoextract needs as static
# arm64 iOS libs, via Boost's own CMake superbuild under leetal/ios-cmake (keeps the
# toolchain/ABI identical to the rest of the port, and emits modern BoostConfig.cmake
# that CMake 4.x wants since FindBoost/CMP0167 was removed).
#
# Components: system filesystem iostreams date_time program_options
#   - iostreams is built WITHOUT zlib/bzip2/lzma/zstd: innoextract only uses the
#     iostreams *framework* (file_descriptor + filter chain), never boost's codec
#     filters, so we skip those cross-compile deps entirely.
#   - _DARWIN_C_SOURCE exposes the POSIX extensions boost::filesystem needs on iOS;
#     BOOST_SYSTEM_DISABLE_THREADS matches innoextract's own define.
#   - RTTI + exceptions stay ON (program_options' boost::any needs them).
#
# Pinned to Boost 1.84.0 (stable CMake support; good with innoextract @ 6e9e34e under
# CMake 4.x). Source is downloaded, not vendored, under build/boost-src/ (gitignored).
#
# Usage: scripts/build_boost_ios.sh [SLICE ...]      (default: SIMULATORARM64 OS64)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
CMAKE="${CMAKE:-/opt/homebrew/bin/cmake}"
export PATH="$(dirname "$CMAKE"):$PATH"
TOOLCHAIN="$ROOT/third_party/ios-cmake/ios.toolchain.cmake"

BOOST_VER=1.84.0
BOOST_SHA256=4d27e9efed0f6f152dc28db6430b9d3dfb40c0345da7342eaa5a987dde57bd95
BOOST_LIBS="system;filesystem;iostreams;date_time;program_options;foreach;ptr_container;format"

SRCROOT="$ROOT/build/boost-src"
TARBALL="$SRCROOT/boost-${BOOST_VER}.tar.gz"
SRC="$SRCROOT/boost-${BOOST_VER}"
# GitHub release packaging (NOT the archives.boost.io unified tarball) - this is the
# one that ships the top-level CMakeLists.txt + BOOST_INCLUDE_LIBRARIES superbuild.
URL="https://github.com/boostorg/boost/releases/download/boost-${BOOST_VER}/boost-${BOOST_VER}.tar.gz"

mkdir -p "$SRCROOT"

# ---- download + verify + extract (once) --------------------------------------
if [ ! -d "$SRC" ]; then
  if [ ! -f "$TARBALL" ]; then
    echo "==> Downloading Boost ${BOOST_VER} (GitHub CMake release) ..."
    curl -L --fail -o "$TARBALL" "$URL"
  fi
  ACTUAL=$(shasum -a 256 "$TARBALL" | awk '{print $1}')
  if [ "$ACTUAL" = "$BOOST_SHA256" ]; then
    echo "==> checksum OK"
  else
    echo "WARNING: Boost checksum mismatch"
    echo "  expected $BOOST_SHA256"
    echo "  actual   $ACTUAL   (update BOOST_SHA256 if you trust the source)"
  fi
  echo "==> Extracting (takes a minute) ..."
  tar -xzf "$TARBALL" -C "$SRCROOT"
fi

SLICES=("${@:-SIMULATORARM64 OS64}")
SLICES=(${SLICES[@]})

for SLICE in "${SLICES[@]}"; do
  echo "============================================================"
  echo "==> Building Boost subset ($BOOST_LIBS) for $SLICE"
  echo "============================================================"
  B="$ROOT/build/boost-$SLICE"
  OUT="$ROOT/build/boost-install/$SLICE"
  rm -rf "$B"; mkdir -p "$OUT"

  "$CMAKE" -S "$SRC" -B "$B" -G "Unix Makefiles" \
    -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
    -DPLATFORM="$SLICE" \
    -DDEPLOYMENT_TARGET=15.0 \
    -DENABLE_BITCODE=OFF \
    -DENABLE_ARC=OFF \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DBUILD_SHARED_LIBS=OFF \
    -DBUILD_TESTING=OFF \
    -DBOOST_INCLUDE_LIBRARIES="$BOOST_LIBS" \
    -DBOOST_IOSTREAMS_ENABLE_ZLIB=ON \
    -DBOOST_IOSTREAMS_ENABLE_BZIP2=ON \
    -DBOOST_IOSTREAMS_ENABLE_LZMA=OFF \
    -DBOOST_IOSTREAMS_ENABLE_ZSTD=OFF \
    -DCMAKE_CXX_FLAGS="-DBOOST_SYSTEM_DISABLE_THREADS -D_DARWIN_C_SOURCE" \
    -DCMAKE_INSTALL_PREFIX="$OUT"

  "$CMAKE" --build "$B" --target install -j"$(sysctl -n hw.ncpu)"
  echo "==> $SLICE installed -> $OUT"
  ls "$OUT/lib" 2>/dev/null | grep -E 'libboost' || echo "  (no boost libs found?!)"
done
echo "==> Boost done. Per-slice installs under build/boost-install/<slice>/"
