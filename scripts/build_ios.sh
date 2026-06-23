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

echo "==> Engine static libs are under build/ios-libs/<slice>/"

# ── On-device data-extractor dependency libs (M5a wartool + M5b innoextract) ──
# Beyond the engine, the app links Wargus's wartool/StormLib (M5a) and the GOG
# installer unpacker innoextract + its Boost subset + liblzma (M5b). Build them
# per slice here so one command produces everything. Set SKIP_EXTRACTOR_DEPS=1
# to skip (e.g. when iterating on the engine only). Boost is the slow one.
if [ "${SKIP_EXTRACTOR_DEPS:-0}" != "1" ]; then
  for SLICE in "${SLICES[@]}"; do
    echo "============================================================"
    echo "==> Extractor deps for $SLICE (wartool, lzma, boost, innoextract)"
    echo "============================================================"
    bash "$HERE/build_wartool_ios.sh"     "$SLICE"
    bash "$HERE/build_lzma_ios.sh"        "$SLICE"
    bash "$HERE/build_boost_ios.sh"       "$SLICE"
    bash "$HERE/build_innoextract_ios.sh" "$SLICE"
  done
fi

# ── Stage every static lib into the Xcode app's Libraries/<sdk>/ ──
# The app project's LIBRARY_SEARCH_PATHS = $(PROJECT_DIR)/Libraries/$(PLATFORM_NAME),
# so each slice's libs go into the matching SDK folder (iphonesimulator/iphoneos).
stage_libs() {
  slice="$1"; sdk="$2"
  dst="$ROOT/ios/Stratagus/Libraries/$sdk"
  echo "==> Staging $slice libs -> ios/Stratagus/Libraries/$sdk/"
  mkdir -p "$dst"
  for d in "ios-libs/$slice" "wartool-libs/$slice" "lzma-libs/$slice" \
           "boost-install/$slice/lib" "innoextract-libs/$slice"; do
    [ -d "$ROOT/build/$d" ] && cp -f "$ROOT/build/$d/"*.a "$dst/" 2>/dev/null || true
  done
  echo "   $(ls -1 "$dst"/*.a 2>/dev/null | wc -l | tr -d ' ') libs staged"
}
for SLICE in "${SLICES[@]}"; do
  case "$SLICE" in
    SIMULATORARM64|SIMULATOR64) stage_libs "$SLICE" iphonesimulator ;;
    OS64|OS)                    stage_libs "$SLICE" iphoneos ;;
    *) echo "==> (slice $SLICE has no known SDK mapping; not staged into Libraries/)" ;;
  esac
done

echo "==> Done. All static libs staged into ios/Stratagus/Libraries/ — ready to build the Xcode app."
