#!/usr/bin/env bash
#
# Stage 2: cross-compile the Stratagus engine + vendored deps as iOS static libs.
#
# Produces, per slice, the engine static lib (stratagus_lib) plus its vendored
# dependency static libs (SDL2, SDL2_image, SDL2_mixer, lua51, png, z, ogg,
# vorbis...). Those .a files get linked into the Xcode app shell in ios/.
#
# Prereq: scripts/build_host_tolua.sh has produced build/host/toluapp.
#
# NOTE: This is the first cross-compile recipe. The vendored SDL/media builds
# under the ios-cmake toolchain are the most likely place to need iteration
# (see docs/GEMINI_QUEUE.md). Run it, read the first error, adjust knobs.
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
ENGINE="$ROOT/engine"
TOOLCHAIN="$ROOT/third_party/ios-cmake/ios.toolchain.cmake"
HOST_TOLUA="$ROOT/build/host/toluapp"
CMAKE="${CMAKE:-/opt/homebrew/bin/cmake}"
DEPLOYMENT_TARGET="${DEPLOYMENT_TARGET:-15.0}"

# Several vendored ExternalProjects call a bare `cmake -E copy` in their install
# steps. When this script runs detached (nohup/osascript) the PATH is minimal
# (/usr/bin:/bin:...) and excludes Homebrew, so `cmake` isn't found. Put it on PATH.
export PATH="$(dirname "$CMAKE"):$PATH"

# Slices to build. OS64 = arm64 device, SIMULATORARM64 = arm64 simulator.
SLICES=("${@:-SIMULATORARM64 OS64}")
SLICES=(${SLICES[@]})

[ -f "$TOOLCHAIN" ]   || { echo "ERROR: missing ios-cmake toolchain at $TOOLCHAIN"; exit 1; }
[ -x "$HOST_TOLUA" ]  || { echo "ERROR: host toluapp missing. Run scripts/build_host_tolua.sh first."; exit 1; }

# Apply the iOS patches onto the clean, pinned upstream submodule checkouts.
# Idempotent (resets tracked files first). Skip with SKIP_PATCHES=1 if you are
# iterating on the C++ directly and don't want your edits reset.
if [ "${SKIP_PATCHES:-0}" != "1" ]; then
  echo "==> Applying iOS patches to submodules (SKIP_PATCHES=1 to bypass)"
  bash "$HERE/apply_patches.sh"
fi

for SLICE in "${SLICES[@]}"; do
  BUILD="$ROOT/build/ios-$SLICE"
  LIBOUT="$ROOT/build/ios-libs/$SLICE"
  echo "============================================================"
  echo "==> Cross-compiling engine for $SLICE"
  echo "============================================================"
  mkdir -p "$LIBOUT"

  # NOTE: use a SINGLE-CONFIG generator (Unix Makefiles), NOT -G Xcode. The old
  # vendored sub-projects (lua, etc.) hardcode single-config output paths like
  # ${PROJECT_BINARY_DIR}/liblua51.a; the Xcode generator's multi-config
  # Release-iphonesimulator/ subdirs break those. This matches the host build and
  # the Vita port (both build with make).
  "$CMAKE" -S "$ENGINE" -B "$BUILD" -G "Unix Makefiles" \
    -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN" \
    -DCMAKE_BUILD_TYPE=Release \
    -DPLATFORM="$SLICE" \
    -DDEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
    -DENABLE_BITCODE=OFF \
    -DENABLE_ARC=OFF \
    -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
    -DBUILD_SHARED_LIBS=OFF \
    `# --- Stratagus knobs ---` \
    -DENABLE_STATIC=ON \
    -DENABLE_USEGAMEDIR=ON \
    -DEAGER_LOAD=ON \
    -DSTRATAGUS_HOST_TOLUAPP="$HOST_TOLUA" \
    -DBUILD_VENDORED_LUA=ON \
    -DBUILD_VENDORED_SDL=ON \
    -DBUILD_VENDORED_MEDIA_LIBS=ON \
    `# --- Drop desktop-hostile / optional features for first bring-up ---` \
    -DWITH_THEORA=OFF \
    -DWITH_OPENMP=OFF \
    -DWITH_STACKTRACE=OFF \
    -DWITH_MNG=OFF \
    -DWITH_BZIP2=OFF \
    -DWITH_OGGVORBIS=ON
  # NOTE: SDL2 / SDL2_image / SDL2_mixer static + no-dlopen configuration is
  # handled INSIDE the vendored macros (engine/third-party/CMakeLists.txt). They
  # already pass SDL2IMAGE_DEPS_SHARED=OFF, SDL2MIXER_DEPS_SHARED=OFF,
  # SDL2MIXER_VORBIS=VORBISFILE (+ *_SHARED=OFF), FLAC/OPUS/MOD=OFF, etc., into
  # the ExternalProject sub-builds. Passing SDL2IMAGE_*/SDL2MIXER_* on this
  # top-level line is wrong-scope and just produces 'unused variable' noise.

  echo "==> Building stratagus_lib (+ its vendored deps) for $SLICE"
  "$CMAKE" --build "$BUILD" --target stratagus_lib -j"$(sysctl -n hw.ncpu)"

  echo "==> Collecting static libraries -> $LIBOUT"
  find "$BUILD" -type f -name '*.a' -exec cp -f {} "$LIBOUT/" \;
  echo "Collected:"
  ls -1 "$LIBOUT" || true
done

echo "==> Done. Static libs are under build/ios-libs/<slice>/"
