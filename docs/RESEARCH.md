# Research notes & prior art

Compiled during initial bring-up. These are the facts the port is built on.

## What Stratagus is

- Cross-platform RTS **engine** written in C++ (GPL-2.0). It is *not* a game by itself.
- Games built on it (each is a data extractor + Lua scripts on top of the engine):
  - **Wargus** — Warcraft II: Tides of Darkness + Beyond the Dark Portal
  - **War1gus** — Warcraft: Orcs & Humans
  - **Stargus** — StarCraft I (pre-alpha)
  - **Wyrmsun**, **Aleona's Tales** — original games on the engine
- Current release line: **3.2.x** (repo HEAD is ahead of that).

## Engine internals relevant to the port

- Entry point: `src/stratagus/main.cpp` -> `int main()` -> `stratagusMain(argc, argv)`.
  Includes `<SDL.h>`, so on iOS SDL's `SDL_main.h` redefines `main`->`SDL_main` and SDL's
  UIKit bootstrap drives the app lifecycle. (Same mechanism as the Quake iOS ports here.)
- **All SDL input/event handling is centralized in `src/video/sdl.cpp`.** It is the single
  place that processes `SDL_MOUSEBUTTONDOWN/UP/MOTION`. There is currently **no** finger/
  touch handling anywhere in the tree — the entire touch scheme is greenfield.
- Rendering uses **SDL_Renderer** (2D), created with `SDL_WINDOW_ALLOW_HIGHDPI` and
  `SDL_WINDOW_FULLSCREEN_DESKTOP`. Falls back to 640x480 if `Video.Width/Height` unset.
  SDL maps this onto Metal/GLES on iOS, so no GL rewrite is needed.
- CMake `cmake_minimum_required(VERSION 3.25)` — modern enough that CMake 4.x is fine.
- Cross-compile knobs already exist:
  `BUILD_VENDORED_LUA`, `BUILD_VENDORED_SDL`, `BUILD_VENDORED_MEDIA_LIBS`,
  and crucially `STRATAGUS_HOST_TOLUAPP` for the host-side bindings generator.
- tolua.cpp generation (CMakeLists ~L1130):
  `tolua++ -L stratagus.lua -o tolua.cpp stratagus.pkg` run from `src/tolua`.

## Prior art (closest -> furthest)

1. **Northfear/stratagus-vita** — PlayStation Vita port. Closest analog to iOS: ARM,
   non-desktop, SDL2, static link, custom gamepad->mouse/keyboard mapping. Build uses
   `-DENABLE_STATIC=ON -DENABLE_USEGAMEDIR=ON -DEAGER_LOAD=ON`. Read its input-mapping code
   for control ideas.
2. **drodin/Stratagus** (`android` branch) — actively maintained Android touch port
   (Google Play, `com.drodin.stratagus`). Best reference for a touch UX + cross-compiled
   SDL2 build. drodin ships other iOS games (Neverball etc.) but **not** Stratagus on iOS,
   so there is no ready-made iOS version to copy.
3. **leetal/ios-cmake** — the de-facto CMake toolchain for iOS/tvOS/visionOS. Supports
   `-DPLATFORM=OS64` (device arm64), `SIMULATORARM64`, and `OS64COMBINED` (fat). This is our
   cross-compile backbone.
4. Official Wargus issue **#188** ("stratagus games on android/ios") is an unfulfilled
   wish — there is no official mobile support, so a clean iOS port is new ground.

## Key risks / open questions

- **R1 (build): vendored deps under ios-cmake.** Will `BUILD_VENDORED_SDL` /
  `BUILD_VENDORED_MEDIA_LIBS` build cleanly with the ios-cmake toolchain, or do some
  vendored sub-projects assume desktop? Mitigation: build deps individually if the combined
  vendored path fights the toolchain. (See docs/GEMINI_QUEUE.md -> Q1.)
- **R2 (UX): RTS-on-touch control mapping.** This is the real design problem, not the build.
  An RTS is mouse+keyboard native. Need: tap=left-click, two-finger-tap/long-press=
  right-click, drag=box-select, two-finger-drag=scroll map, on-screen command buttons, and
  a toggleable key bar. (See docs/CONTROLS.md.)
- **R3 (data): legal test data.** Use the freeware WC2 demo for dev. (See docs/GAME_DATA.md.)

## References

- Engine: https://github.com/Wargus/stratagus
- Vita port: https://github.com/Northfear/stratagus-vita
- Android port: https://github.com/drodin/Stratagus/tree/android
- ios-cmake: https://github.com/leetal/ios-cmake
- Mobile wish issue: https://github.com/Wargus/stratagus/issues/188
- Project site: https://stratagus.com/
