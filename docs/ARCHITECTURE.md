# Architecture & build plan

## High-level shape

Mirror the existing SDL game ports in `~/dev` (Quake3-iOS, RTCW-iOS): the C/C++ engine is
compiled for iOS and linked into a thin native app shell that owns the iOS lifecycle, the
touch UI, and the on-screen controls. SDL2 is the bridge.

```
+--------------------------------------------------------------+
|  iOS app (ios/)                                              |
|  - Swift/Obj-C: AppDelegate, GameViewController             |
|  - SDL_uikit bootstrap calls engine main()                  |
|  - Touch overlay: gestures + on-screen buttons + key bar    |
+----------------------------+---------------------------------+
                             | links
                             v
+--------------------------------------------------------------+
|  libstratagus.a  (engine/, cross-compiled via ios-cmake)    |
|  + libSDL2.a, libSDL2_image.a, libSDL2_mixer.a              |
|  + liblua5.1.a, libpng.a, libz.a (+ ogg/vorbis/theora opt.) |
+--------------------------------------------------------------+
```

## Why CMake cross-compile (not a hand-built Xcode target for the engine)

Stratagus has a large dependency graph (SDL2 x3, Lua+tolua++, png, z, ogg/vorbis/theora)
and a build-time code generator (tolua++). Reproducing all of that as hand-maintained Xcode
targets is brittle. Instead we use the engine's own CMake with the **ios-cmake** toolchain
and its `BUILD_VENDORED_*` options to produce static libraries, then link those into a
minimal Xcode app. This keeps us close to upstream and easy to re-sync.

## Stage 1 — host tolua++  (`scripts/build_host_tolua.sh`)

Configure the engine natively (arm64 macOS) with `-DBUILD_VENDORED_LUA=ON` and build only
the tolua++ generator target. Output: a host `tolua++` binary we cache under
`build/host/`. This is fed to stage 2.

## Stage 2 — iOS libraries  (`scripts/build_ios.sh`)

For each iOS platform slice (device `OS64`, simulator `SIMULATORARM64`):

```
cmake -S engine -B build/ios-<slice> -G Xcode \
  -DCMAKE_TOOLCHAIN_FILE=third_party/ios-cmake/ios.toolchain.cmake \
  -DPLATFORM=<slice> -DDEPLOYMENT_TARGET=15.0 \
  -DENABLE_STATIC=ON -DENABLE_USEGAMEDIR=ON \
  -DBUILD_VENDORED_LUA=ON -DBUILD_VENDORED_SDL=ON -DBUILD_VENDORED_MEDIA_LIBS=ON \
  -DSTRATAGUS_HOST_TOLUAPP=build/host/tolua++ \
  -DCMAKE_DISABLE_FIND_PACKAGE_OpenMP=ON
cmake --build build/ios-<slice> --config Release
```

Notes:
- `ENABLE_USEGAMEDIR=ON` keeps data in a per-app directory (sandbox-friendly), matching
  what the Vita port does.
- OpenMP is disabled (no libomp on the iOS toolchain by default; engine treats it optional).
- Theora/Ogg/Vorbis are optional; if they fight the toolchain we disable intro videos first
  and revisit.
- Static libs are required (no dynamic 3rd-party dylibs on iOS App Store builds).

## Stage 3 — Xcode app shell  (`ios/`)

A small app target that:
- Adds SDL2's iOS launch path (`SDL_UIKitAppDelegate` subclass) so UIKit hands off to the
  engine's `main()` via `SDL_main`.
- Bundles the engine static libs + headers.
- Forces landscape, full-screen, high-DPI; sets `Video.Width/Height` to the device's native
  point/pixel size before the engine creates its window.
- Hosts the **touch overlay** (see CONTROLS.md): a transparent UIView above the SDL view
  with gesture recognizers + on-screen buttons that synthesize SDL mouse/keyboard events.

Reuse from the existing ports: `JoyStickView.swift` (map-scroll nub),
`SDL_uikitviewcontroller+Additions.swift` (lifecycle hooks), bridging header pattern.

## Integration points in the engine

- `src/video/sdl.cpp` — the only event-handling file. Two options for touch:
  (a) translate finger events to synthetic mouse events here, or
  (b) keep translation in the native overlay and inject via `SDL_PushEvent`/`SDL_WarpMouse`.
  Plan: (b) for richness (gestures, buttons) with a minimal (a) fallback for raw tap=click.
- Window setup in `src/video/sdl.cpp` (~L406) already uses fullscreen-desktop + HIGHDPI; we
  only need to feed it the right dimensions from the shell.

## Milestones

- M0  Scaffold + research + scripts (this commit).
- M1  Host tolua++ builds. (stage 1 green)
- M2  Engine + deps cross-compile to a simulator static lib. (stage 2 green, sim)
- M3  Xcode shell launches engine to its main menu in the simulator (no real controls yet).
- M4  Core touch controls: tap-select, drag-box-select, command buttons, map scroll.
- M5  Device build + signing; data import flow; freeware WC2 demo runs end-to-end.
- M6  Polish: right-click semantics, key bar, save/load, audio, intro video decision.
