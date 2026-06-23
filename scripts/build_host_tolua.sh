#!/usr/bin/env bash
#
# Stage 1: build a HOST (macOS arm64) tolua++ binary.
#
# Stratagus generates its Lua<->C++ bindings at build time with the `toluapp`
# generator. When cross-compiling for iOS that generator must run on the host,
# so we build it natively here and later pass it via -DSTRATAGUS_HOST_TOLUAPP.
#
# The vendored Lua is built as a CMake ExternalProject named `lua`, which
# compiles lua51 + the `toluapp` generator binary inside its own build tree at
# third-party/lua/src/lua-build/toluapp. So we build the `lua` target, then
# locate the toluapp binary it produced.
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
ENGINE="$ROOT/engine"
BUILD="$ROOT/build/host"
OUT="$ROOT/build/host/toluapp"     # final cached location

CMAKE="${CMAKE:-/opt/homebrew/bin/cmake}"

echo "==> Host tolua++ build"
echo "    engine: $ENGINE"
echo "    build:  $BUILD"

# Ensure the vendored deps submodule is present (toluapp lives there).
if [ ! -f "$ENGINE/third-party/CMakeLists.txt" ]; then
  echo "ERROR: engine/third-party submodule not initialized."
  echo "Run: (cd '$ENGINE' && git submodule update --init --recursive --depth 1)"
  exit 1
fi

mkdir -p "$BUILD"

# Configure the engine natively with vendored deps ON so configure needs no
# system SDL/lua. We will only *build* the toluapp target, so SDL/theora/engine
# are never compiled here.
"$CMAKE" -S "$ENGINE" -B "$BUILD" \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
  -DBUILD_VENDORED_LUA=ON \
  -DBUILD_VENDORED_SDL=ON \
  -DBUILD_VENDORED_MEDIA_LIBS=ON \
  -DWITH_THEORA=OFF \
  -DWITH_OPENMP=OFF \
  -DWITH_STACKTRACE=OFF

echo "==> Building the vendored 'lua' ExternalProject (produces lua51 + toluapp)"
"$CMAKE" --build "$BUILD" --target lua --config Release -j"$(sysctl -n hw.ncpu)"

echo "==> Locating built toluapp binary"
FOUND="$(find "$BUILD" -type f -name toluapp -perm -111 2>/dev/null | head -n1 || true)"
if [ -z "$FOUND" ]; then
  # fall back: any file named toluapp
  FOUND="$(find "$BUILD" -type f -name toluapp 2>/dev/null | head -n1 || true)"
fi
if [ -z "$FOUND" ]; then
  echo "ERROR: could not find built toluapp under $BUILD"
  exit 1
fi

cp -f "$FOUND" "$OUT"
chmod +x "$OUT"
echo "==> Host tolua++ ready:"
echo "    $OUT"
file "$OUT" || true
"$OUT" -v 2>&1 | head -n1 || true
