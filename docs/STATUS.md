# Status

Live checklist. Update as milestones land.

## Done
- [x] Research: engine arch, deps, prior art (Vita/Android), entry point, event path.
- [x] Scaffold repo at ~/dev/stratagus-ios.
- [x] Clone engine (Wargus/stratagus) + ios-cmake toolchain.
- [x] Initialize engine/third-party submodule (Wargus/dependencies, vendored deps).
- [x] Verify CMake 4.x compatibility (all subdirs >= 3.5) and correct option names.
- [x] Write stage-1/stage-2 build scripts with verified flags.
- [x] M1: host `toluapp` builds and runs (arm64, tolua++-1.0.92) -> build/host/toluapp.
- [x] **M2: full engine + all vendored deps cross-compile to SIMULATORARM64 static libs.**
      `libstratagus_lib.a` = arm64 archive, 185 objects, 6.4 MB, in build/ios-libs/SIMULATORARM64/
      alongside SDL2/_image/_mixer/main, guisan, lua/tolua++, ogg/vorbis(+enc/file), png16, z.
- [x] **M2b: same for OS64 (device).** `libstratagus_lib.a` arm64 device archive in build/ios-libs/OS64/.
- [x] **M3 (shell): ios/Stratagus app builds, links the engine, and launches in the simulator.**
      Hand-written Xcode project links all 14 .a + frameworks via build settings
      (LIBRARY_SEARCH_PATHS=$(PROJECT_DIR)/Libraries/$(PLATFORM_NAME) + OTHER_LDFLAGS).
      Obj-C shell (main/AppDelegate/SceneDelegate/GameViewController.mm/StratagusDataHelper)
      adopts the iOS-27 scene lifecycle and calls stratagusMain(). Verified launching on a
      booted iPhone 15 Pro sim: scene comes up, GameViewController runs, data-gate alert shows.
      The iOS-27 window-graft bridge (iOS_GraftSDLWindow) is wired engine<->shell.
- [x] **M4: touch controls** (engine-side, `STRATAGUS_TOUCH_INPUT`). Tap = left-click,
      double-tap = select-type, drag = box-select, long-press / two-finger tap = right-click,
      two-finger drag = pan, three-finger tap = Esc. See CONTROLS.md.
- [x] **On-screen keyboard**: auto show/hide on field focus, **Done**-button + Return dismiss,
      and **auto-lift** (focused field rises above the keyboard via `SDL_SetTextInputRect`).
- [x] **Single-player is fully playable** on real WC2 data — skirmish + campaign, load/save
      (saves visible in the Files app), audio (WAV). Verified in the simulator.
- [x] **App icon** wired (1024px master -> `actool` AppIcon set, `CFBundleIconName=AppIcon`).
- [x] **Multiplayer connect made non-blocking** (bounded ~3 s `select()` connect; ends the
      1-2 min freeze). The online lobby's metaserver `network.stratagus.de:6112` is **down
      server-side upstream**; **direct-IP / LAN still works**. See PATCHES.md 17 / Q6.
- [x] **Repo restructured to a single patch-based repo** (`rebelancap/stratagus-ios`):
      `engine` + `wargus-src` are submodules pinned to clean Wargus upstream; all iOS changes
      are diffs in `patches/`, applied by `build_ios.sh`. Validated by a from-clean rebuild
      that reproduces the working build byte-for-byte. See README + PATCHES.md.

## In progress
- [ ] **M5a: on-device Warcraft II data extractor** (no Mac needed). User picks
      `Install.mpq` + `Support/` (BNE/GoG layout) in the app; we run Wargus's `wartool`
      in-process to build `Documents/data.Wargus`, then copy bundled Wargus assets in.
  - [x] Cloned Wargus (wargus-src/) incl. StormLib (MPQ reader) + wartool.cpp.
  - [x] **StormLib cross-compiles to iOS** (build/wartool-libs/<slice>/libstorm.a, arm64).
  - [x] **wartool compiles to iOS** -> libwartool.a (arm64, both slices), `wartoolMain`
        exported. Build: scripts/build_wartool_ios.sh + tools/wartool-ios/CMakeLists.txt.
  - [x] **Patched wartool's `system()`/`execv` sites** for iOS (in-process CopyFile;
        ffmpeg music/video skipped -> WAV music, no intro videos); error() throws instead
        of exit() on iOS. See PATCHES.md "On-device data extractor".
  - [x] **Bundled Wargus assets** (scripts/campaigns/maps/shaders/contrib, ~15 MB) into the
        app as WargusAssets/ (blue folder ref in pbxproj -> copied into the .app).
  - [x] **Import UI + bridge wired**: DataImportViewController (UIDocumentPicker folder pick
        + progress) -> WartoolBridge.mm (copies assets, calls wartoolMain in-process, catches
        the C++ error throw) -> writes Documents/data.Wargus. GameViewController presents it
        when data is absent and launches the engine (cwd=data.Wargus) on completion.
  - [x] **App builds, links (+libwartool/+libstorm/+libbz2), installs, launches; the import
        screen renders in the simulator.** (Screenshot build/sim_import_screen.png.)
  - [x] **END-TO-END VALIDATED on real GOG WC2 data**: on-device wartool extracted
        data.Wargus (2042 files, ~13s) and **the engine renders the real WC2 main menu**
        in the simulator. (build/sim_title.png.) Two fixes were needed:
          * iOS-27 window graft: iOS_GraftSDLWindow was messaging an SDL_Window* as a
            UIWindow (SIGSEGV). Fixed to pull the real UIWindow via SDL_GetWindowWMInfo
            (SceneDelegate.m + #import <SDL2/SDL_syswm.h>).
          * contrib graphics: replicate Wargus's CMake install rules that place
            contrib/*.png into graphics/ui|missiles|ui/cursors (WartoolBridge
            placeContribGraphicsFrom:). Lua refs e.g. ui/black_title.png.
        Non-fatal at boot (expected): missing preferences.lua (first run), skipped title
        videos (no theora), one missing skeleton sound.
  - [ ] Remove TEMP test hooks before release: Documents/_wc2_src staging + the headless
        auto-extract path in GameViewController; setvbuf debug lines are harmless to keep.
  - [ ] GOG installer (.exe/.bin) currently needs Mac-side innoextract to produce
        Install.mpq + Support/. True no-Mac GOG support = port innoextract to iOS (see Next).

## Next
- [ ] **M5b: on-device GOG extraction** — port `innoextract` (needs a Boost subset, Q5;
      liblzma already cross-compiles via `scripts/build_lzma_ios.sh`) so a GOG `.exe`/`.bin`
      can be unpacked on the phone with no Mac. Then drop the temp `_wc2_src` staging hooks.
- [ ] **Device build + signing**: real-device run; ship an IPA via a GitHub Release
      (Ad-Hoc / fakesign; testers self-sign with AltStore / Sideloadly / TrollStore).
- [ ] **Q4 desync root-cause** (single-player self-check; disruptive side effects already
      gated to network-only). Open — see GEMINI_QUEUE.md.
- [ ] **M6 polish**: on-screen command/hotkey bar, group buttons, magnifier loupe, haptics;
      verify long-press / three-finger on a real device.

## Known issues / watch-list
- Vendored SDL/media under ios-cmake was the main break point; cleared via the patch series
  in PATCHES.md (single-config Makefiles generator, cmake-on-PATH, Classic-Mac/TARGET_OS_MAC
  header guards in zlib & libpng, lua iOS stubs, SDL -Werror, JPEG dropped, Annex-K checks).
- ENABLE_TOUCHSCREEN is vestigial (USE_TOUCHSCREEN unused in src) - not a shortcut.
- SDL 2.0.18+ uses Metal renderer on iOS by default -> app frameworks likely Metal/MetalKit,
  not OpenGLES (confirm at M3).
- Filesystem MCP `create_directory` hangs on this machine; using osascript mkdir as fallback.
