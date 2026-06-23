# Engine patches (stratagus-ios deltas)

All iOS changes to the upstream submodules live as diffs in **`patches/`** and are applied
onto clean, pinned Wargus checkouts at build time (`scripts/build_ios.sh` calls
`scripts/apply_patches.sh`, which `git apply --3way`s each patch). The submodules themselves
stay parked on untouched upstream commits:

| submodule            | patch                       | pinned upstream                |
|----------------------|-----------------------------|--------------------------------|
| `engine`             | `patches/engine.patch`      | Wargus/stratagus `3d87c93`     |
| `engine/third-party` | `patches/third-party.patch` | Wargus/dependencies `58de69c`  |
| `wargus-src`         | `patches/wargus-src.patch`  | Wargus/wargus `c7fba69`        |

After editing C++ in a submodule, run `scripts/export_patches.sh` to regenerate the patch
files from the working trees. To bump upstream: checkout a newer commit in the submodule,
rebuild (patches re-apply), resolve any conflicts, re-export. Each edit is also tagged
in-source with a `[stratagus-ios patch]` comment, so it stays greppable:

```
grep -rn "stratagus-ios patch" engine
```

Summary of the deltas:

## engine/CMakeLists.txt
1. **Gate optional vendored media libs** behind their `WITH_*` flags. bzip2/mng/theora use
   desktop-only build steps (plain Makefiles / host assumptions) that don't cross-compile to
   iOS. With `-DWITH_BZIP2=OFF -DWITH_MNG=OFF -DWITH_THEORA=OFF` they are skipped entirely
   (also drops jpeg+lcms that mng pulled in).
2. **Guard `add_dependencies(stratagus_lib bzip2|mng|theora)`** with `if(TARGET ...)`, since
   those targets no longer exist when the libs are gated off.

## engine/third-party/CMakeLists.txt  (Wargus/dependencies submodule)
3. **Forward leetal/ios-cmake slice selection** (`PLATFORM`, `DEPLOYMENT_TARGET`,
   `ENABLE_BITCODE`, `ENABLE_ARC`, `ENABLE_VISIBILITY`) into `STRATAGUS_EXTERNAL_CMAKE_ARGS`
   so every vendored ExternalProject builds for the SAME iOS slice as the engine. Guarded by
   `if(DEFINED PLATFORM)` so non-iOS cross builds (Vita, etc.) are unaffected.
4. **Disable JPEG in vendored SDL_image** (`SDL2IMAGE_JPG=OFF`, drop `vendored_jpeg()` and
   the `jpeg` dependency/libs). Stratagus/Wargus use PNG only, and the bundled libjpeg
   ExternalProject does not cross-compile cleanly.
5. **`-DSDL_WERROR=OFF` on the vendored SDL2 build.** SDL2 promotes a benign
   `-Wdeclaration-after-statement` to an error under the very new AppleClang (Xcode 26.5);
   turning off SDL's -Werror lets its own source compile.

## engine/third-party/SDL/CMakeLists.txt
6. **Don't promote `-Wdeclaration-after-statement` to an error** (it's added
   unconditionally, NOT gated by `SDL_WERROR`). SDL's own iOS timer code
   (`src/timer/unix/SDL_systimer.c`, `__APPLE__` branch) violates it and the very new
   AppleClang in Xcode 26.5 is stricter. We also pass `-DSDL_WERROR=OFF` from the
   vendored macro for good measure.

## engine/third-party/lua-5.1.5/src/loslib.c
7. **Stub `os.execute` / `os.tmpname` on iOS.** iOS marks `system()` and `tmpnam()` as
   unavailable. Guarded by `TARGET_OS_IPHONE` so the host tolua++ build (macOS) is unaffected.
   Stratagus uses neither function.

## More vendored-dep patches (Classic-Mac / iOS header & build fixes)
8. **zlib `zutil.h`** (`SDL_image/external/zlib/`): the `#if defined(MACOS) ||
   defined(TARGET_OS_MAC)` block fires on iOS (TARGET_OS_MAC is 1 on all Apple
   platforms) and did `#define fdopen(fd,mode) NULL`, clobbering the system
   `fdopen` declaration. Guarded the NULL define with `!defined(__APPLE__)`.
9. **zlib `CMakeLists.txt`**: wrapped the example/minigzip/example64/minigzip64
   test executables in `if(FALSE)` — not needed and they fail to link for the sim.
10. **libpng `pngpriv.h`**: the `... || defined(TARGET_OS_MAC)` Classic-Mac branch
    pulled in `<fp.h>` (nonexistent on iOS). Excluded modern Apple via
    `!defined(__APPLE__)` so it uses `<math.h>`.
11. **vendored_png CMAKE_ARGS** (`third-party/CMakeLists.txt`): pass
    `-DPNG_TESTS=OFF -DPNG_SHARED=OFF -DPNG_STATIC=ON -DSKIP_INSTALL_ALL=ON
    -DPNG_HARDWARE_OPTIMIZATIONS=OFF`. Skips libpng's tool/test exes (pngfix/pngtest
    are MACOSX_BUNDLE under ios-cmake and break configure/link), its own install
    (we copy headers ourselves), and its ARM-NEON run-time-detection code (which
    needs a platform file iOS doesn't provide; NEON is always present on arm64).

## engine/CMakeLists.txt (Annex-K feature checks)
12. **`check_symbol_exists` instead of `check_function_exists`** for `strcpy_s` /
    `strncpy_s`. `check_function_exists` only links a bare prototype and gives a
    FALSE POSITIVE on Apple (Darwin resolves the symbol), so `HAVE_STRCPYS` was set
    and the engine skipped its own fallback prototype in `util.h`, failing with
    'undeclared identifier strcpy_s' (Apple's <string.h> doesn't declare Annex-K).
    Now matches the existing `strcat_s` check. NOTE: when iterating, the stale
    `HAVE_STRCPYS:INTERNAL=1` must be cleared from the build dir's CMakeCache.txt
    (CMake check_* macros skip if the result var is already cached).

## engine/src/video/sdl.cpp (M3 iOS-27 window graft)
13. **Graft SDL's UIWindow onto the active UIWindowScene on iOS.** Right after
    `SDL_CreateWindow` (and its null-check) in `InitVideoSdl()`, call
    `iOS_GraftSDLWindow(TheWindow)` under `#if defined(__APPLE__) && TARGET_OS_IPHONE`.
    Under the iOS 27 SDK SDL makes a UIWindow with no windowScene, which iOS hides
    (black screen); the app shell's bridge attaches the scene + makes it key/visible.
    The `extern "C"` declaration lives at FILE scope (block-scope linkage specs are
    illegal C++); `#include <TargetConditionals.h>` added under `__APPLE__`.
    UPDATE: the graft was passing the `SDL_Window*` straight to the bridge as if it were a
    `UIWindow` (SIGSEGV in `objc_msgSend`). The bridge (`SceneDelegate.m`) now pulls the real
    `UIWindow` via `SDL_GetWindowWMInfo` (`wmInfo.info.uikit.window`). Verified: the WC2 menu
    renders on-device-extracted data.

## engine/src/video/sdl.cpp (M4 touchscreen input)
14. **Cross-platform touch -> RTS input.** Guarded by `STRATAGUS_TOUCH_INPUT`
    (`(__APPLE__ && TARGET_OS_IPHONE) || __ANDROID__`). Disables SDL's touch->mouse
    synthesis (`SDL_HINT_TOUCH_MOUSE_EVENTS=0`) and adds `HandleFingerEvent()` + a
    `case SDL_FINGERDOWN/MOTION/UP` in `SdlDoEvent`. A small gesture state machine maps:
    one-finger tap -> left click; one-finger drag -> left-button drag (box-select);
    two-finger tap -> right click; two-finger drag -> map pan via `CViewport::Set`. Finger
    coords (normalized) -> logical render coords via `SDL_RenderWindowToLogical`; injected as
    synthetic SDL mouse events so guichan widgets also see them. Includes `<algorithm>` and
    `viewport.h` inside the guard. Rationale for engine-side (vs UIKit overlay): single
    coordinate space, direct `InputMouse*`/viewport access, and it also serves a future
    Android build. (The upstream engine has no native gesture code; mobile otherwise relies
    purely on SDL touch->mouse synthesis = left-click only.)
    UPDATE (two-finger tap robustness): the second finger no longer starts a pan immediately
    (sub-pixel jitter was setting `TouchMoved` and cancelling the tap, so two-finger tap /
    Option-click "move" stopped registering). Now panning is **deferred** until the PRIMARY
    finger travels past the drag threshold, and pan deltas are taken from the primary finger
    only — so a stationary two-finger touch stays a tap (-> right-click) and the secondary
    finger's jitter can't cancel it.

## engine/src/video/sdl.cpp + engine/third-party/SDL (M5a on-screen keyboard show/dismiss)
15. **Automatic on-screen keyboard, with a visible Done button to dismiss it.** Two parts,
    both `[stratagus-ios patch]`:
    - **Engine poll** (`TouchUpdateScreenKeyboard()`, per-frame in `WaitEventsOneFrame`):
      shows the soft keyboard (`SDL_StartTextInput`) while a `gcn::TextField`/`gcn::TextBox`
      is focused or the in-game line editor is active (`KeyState == EKeyState::Input`),
      else `SDL_StopTextInput`. The engine's one-shot `SDL_StartTextInput()` at startup runs
      before the iOS view is first-responder-ready, so the keyboard never showed; the poll
      fixes that. **Showing is gated on our own intent flag (`keyboardShown`), NOT on
      `SDL_IsTextInputActive()`** — SDL's live state flips transiently while the keyboard
      animates, and an earlier version that read it directly suppressed the very first show
      (regression). Focused widget read via `Gui->getTop()->_getFocusHandler()->getFocused()`.
    - **Dismissal.** The keyboard covers controls beneath the field (e.g. the Save button in
      the save-game dialog). A new `extern "C" void Stratagus_RequestKeyboardDismiss(void)`
      in sdl.cpp sets a flag the poll consumes: it hides the keyboard and **latches** the
      dismissal against the focused field so the poll doesn't immediately re-open it; the
      latch clears when focus moves to another widget (so the next field still gets a kbd).
    - **SDL Done button** (`engine/third-party/SDL/src/video/uikit/SDL_uikitviewcontroller.m`):
      `initKeyboard` now gives the hidden `UITextField` an `inputAccessoryView` — a
      `UIToolbar` with a right-aligned **Done** `UIBarButtonItem` (the iPad-style dismiss).
      Its action `-stratagusDismissKeyboard` and `textFieldShouldReturn:` both call the weak
      `Stratagus_RequestKeyboardDismiss()` (declared `__attribute__((weak))` so SDL still
      links without the engine), routing both Done and Return through the same poll path. The
      old `SDL_HINT_RETURN_KEY_HIDES_IME` approach was dropped (it called `SDL_StopTextInput`
      directly, fighting the poll and breaking cross-field re-show).
    - **Keyboard auto-lift (the field follows above the keyboard).** Showing the keyboard
      alone doesn't move the view, so a field in the lower half of the screen stayed hidden
      behind it. Before each `SDL_StartTextInput()`, the poll now computes the focused
      widget's absolute screen rect (summing `getX()/getY()` up the gcn parent chain), maps it
      to window points via `SDL_RenderLogicalToWindow`, and hands it to `SDL_SetTextInputRect()`.
      SDL's UIKit `updateKeyboard` then slides the SDL view up just enough to keep that rect
      visible above the keyboard and restores it on dismiss. The engine simply never fed this
      standard SDL hook before; no app-side scroll logic is needed. Verified on the lowest
      fields (e.g. the save-game name field).
    - **Build note:** SDL2 is a CMake `ExternalProject` (`vendored_sdl`); editing the `.m`
      then `cmake --build .../SDL2/src/SDL2-build` fails with "Wrong SDL_config.h" because
      the project's INSTALL step copied the *template* `SDL_config.h` over the generated one.
      Re-run `cmake <SDL2-build>` first (regenerates the real config), then `cmake --build`;
      copy the resulting `libSDL2.a` to `ios/Stratagus/Libraries/iphonesimulator/`. The
      engine↔SDL link is verified by `nm`: `_Stratagus_RequestKeyboardDismiss` is `T` in
      `libstratagus_lib.a` and `U` in `libSDL2.a`.

## engine/src/network/network.cpp (M5a single-player desync side-effects)
16. **Don't treat the single-player replay self-check as a multiplayer desync.** Stratagus
    reuses the network command-queue/sync machinery in single player (`NetworkOnStartGame`
    sets `NetworkLag=1` "for determinism in replays"), so `NetworkExecCommand_Sync` runs and,
    on a (spurious) hash/seed mismatch, was showing "Network out of sync", **pausing the
    game**, and writing a `desync_savegame_*.sav` every ~5 s — all meaningless with no peer.
    The detection and the diagnostic logging (one-time first-desync dump + a throttled
    `[single-player sync]` heartbeat) still run in both modes, but the disruptive side effects
    (banner, pause, autosave, per-cycle error spam, force-enabling debug print) are gated
    behind `IsNetworkGame()`. The underlying mismatch is analytically impossible on one
    machine (queued hash and local sample are written from the same variable in the same
    call; serialize/deserialize is symmetric) — root-cause is **open**, see GEMINI_QUEUE.md Q4.

## engine/src/network/net_lowlevel.cpp + online_service.cpp (multiplayer connect timeout)
17. **Non-blocking, bounded TCP connect (kills the multi-minute UI freeze).** Joining the
    online lobby calls `NetConnectTCP`, which used a **blocking** BSD `connect()` on the main
    thread; against an unreachable metaserver that hangs ~1-2 min (full SYN timeout) with the
    whole app frozen. `NetConnectTCP` now sets the socket non-blocking, issues `connect()`,
    `select()`s with a `kConnectTimeoutMs = 3000` cap (checking `SO_ERROR`), then restores
    blocking mode on success — handled for both POSIX and Winsock. In `online_service.cpp` the
    connect site `Close()`s the socket on failure and drops `retries` 30 -> 1 (the old loop
    assumed a non-blocking socket it never actually had). A refused port now fails in ~150 ms,
    a dropped SYN in <=6 s, and a reachable server connects normally. Tagged
    `[stratagus-ios patch]`.

    **Context (not a defect in this port).** The canonical metaserver
    `network.stratagus.de:6112` — the `OnlineServer` default in
    `wargus-src/scripts/stratagus.lua` — is **down server-side** (port 6112 refused; confirmed
    via the Stratagus Discord and cross-checked with Gemini, no active public alternative). So
    the online *lobby* is unusable until upstream restores it, but **direct-IP / LAN
    multiplayer still works** (Multiplayer -> Join -> enter an IP, the engine's
    `NetworkSetupServerAddress` path). This patch only makes the failure fast and non-blocking
    instead of a long hang. See GEMINI_QUEUE.md Q6.

## iOS app shell (ios/Stratagus) — link-time notes (not engine patches)
- **Link everything via build settings**, not per-file PBX entries:
  `LIBRARY_SEARCH_PATHS = $(PROJECT_DIR)/Libraries/$(PLATFORM_NAME)` (folders named
  `iphonesimulator`/`iphoneos`) + all `-l`/`-framework` flags in `OTHER_LDFLAGS`. Keeps
  the hand-written pbxproj tiny (only the .m/.mm sources need file refs).
- **GameViewController is .mm** (Obj-C++) so the C++ engine/SDL symbols resolve and the
  C++ runtime is linked (also `-lc++`).
- **native_midi_stubs.c**: SDL2_mixer compiles its native-MIDI dispatcher, whose
  `native_midi_*` symbols are undefined on iOS. We add no-op stubs (Stratagus uses OGG, not
  MIDI; `native_midi_detect()` returns 0 so the path is never taken). Cleaner long-term fix:
  rebuild SDL2_mixer with the native-MIDI backend disabled.
- **Frameworks**: SDL2's iOS build pulls in (beyond q2repro's minimal set) AVFoundation,
  GameController, CoreHaptics, CoreMotion, CoreVideo, CoreText, ImageIO, Security and
  CoreBluetooth — all linked via OTHER_LDFLAGS.
- Code signing disabled for the simulator slice (revisit for device at M5).
- **App icon**: `ios/Stratagus/Stratagus/Assets.xcassets/AppIcon.appiconset` — a 1024px
  master (`icon-1024.png`) that `actool` compiles into the AppIcon set
  (`CFBundleIconName=AppIcon`); shows on the home screen / task switcher.

## Build-script choices (scripts/build_ios.sh) — not engine patches, but related
- Use the **Unix Makefiles** generator, NOT `-G Xcode`. The Xcode generator is multi-config
  and writes outputs into `Release-iphonesimulator/` subdirs, which breaks vendored
  sub-projects that hardcode single-config paths (e.g. `${PROJECT_BINARY_DIR}/liblua51.a`).
  Single-config Makefiles matches the host build and the Vita port.
- SDL satellite static/no-dlopen config is left to the vendored macros (they already pass
  `SDL2IMAGE_DEPS_SHARED=OFF`, `SDL2MIXER_DEPS_SHARED=OFF`, `VORBIS=VORBISFILE`, etc.).

## On-device data extractor (wartool) — iOS patches  [M5a]
Goal: run Wargus's `wartool` in-process on the iPhone to build `data.Wargus` from the
user's `Install.mpq` + `Support/` (Battle.net/GoG). Sources live in `wargus-src/`; the
iOS static lib is built by `scripts/build_wartool_ios.sh` via `tools/wartool-ios/CMakeLists.txt`
into `build/wartool-libs/<slice>/{libstorm.a,libwartool.a}`. All patches tagged
`[stratagus-ios patch]`.

1. **StormLib** (MPQ reader, `wargus-src/StormLib`) cross-compiles unmodified: static lib,
   `STORM_BUILD_TESTS=OFF`, `STORM_SKIP_INSTALL=ON`; its `find_package(ZLIB/BZip2)` resolves
   against the iOS SDK (libz.tbd + libbz2.tbd). No source changes needed.
2. **engine/gameheaders/stratagus-gameutils.h** (shared header; all changes guarded by
   `TARGET_OS_IPHONE` so desktop/engine builds are byte-for-byte unchanged):
   - `error()` showed a `tinyfd_messageBox` then `exit(-1)`. On iOS that means no host app
     and a killed process, so the iOS branch logs to stderr and `throw`s a `std::runtime_error`
     (still `[[noreturn]]`) — the in-process wrapper catches it and reports failure.
   - The desktop-only `stratagus-tinyfiledialogs.h` include is skipped on iOS; it also
     defined `SLASH`, so we `#define SLASH "/"` in the iOS branch. Added `<stdexcept>` and
     `#include <TargetConditionals.h>` (in the `__APPLE__` block).
3. **wargus-src/wartool.cpp** (iOS has no usable `system()`/`execv`):
   - `CopyFile()` used `system("cp …")` → iOS branch does an in-process fread/fwrite copy.
   - `ConvertMusic()` two `system("ffmpeg …")` (WAV→OGG) → iOS forces ret=1 so music stays
     `.wav`; wartool then writes `wargus.music_extension=".wav"` and SDL_mixer plays WAV.
   - `ConvertVideo()` `system("ffmpeg …")` (SMK→OGV) → iOS forces ret=1 (only runs with `-v`,
     which we never pass); intro videos are skipped.
   - `ExtractImplicitExpansion()` `execv()` re-exec → iOS returns -1 (can't re-exec an app).
   - `int main()` renamed to `int wartoolMain(int,char**)` so the app calls it in-process
     (mangled `__Z11wartoolMainiPPc`). Added `#include <TargetConditionals.h>`.
4. **tools/wartool-ios/rip_music_ios.cpp**: stub `RipMusic()` returning -1 (upstream
   `rip_music_unix.cpp` rips CD audio via cdparanoia — irrelevant/unavailable on iOS, and
   the call is guarded out for Battle.net/GoG data). Excluded from the build; stub provides
   the symbol.
5. **tools/wartool-ios/CMakeLists.txt** builds `{pud.cpp, wartool.cpp, xmi2mid.cpp,
   rip_music_ios.cpp}` → `libwartool.a` with `-DUSE_STORMLIB` and include dirs:
   wargus-src, StormLib/src, engine/gameheaders, the engine's libpng source dir, and the
   per-slice libpng build dir (for generated `pnglibconf.h`). `VERSION` is already in
   `wartool.h`. zlib/bzip2 headers come from the SDK; png from our libpng16.a.

Result: `libstorm.a` (arm64, ~621 KB) + `libwartool.a` (arm64, ~491 KB), `wartoolMain`
exported, zero residual `system()` references. App links `-lwartool -lstorm -lpng16 -lbz2 -lz`.
Tradeoffs: no intro videos, WAV (not OGG) music; everything else extracts fully.
