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
- [x] **M5b: on-device GOG extraction (build + integration).** A GOG Warcraft II installer
      (`setup_*.exe` + `.bin`) is unpacked on the phone with no Mac, in-process, via a
      cross-compiled `innoextract` + Boost subset + liblzma. The importer auto-detects a
      GOG-installer folder and chains innoextract -> the existing wartool path -> data.Wargus.
      App builds, links, installs, launches, runs (sim). See PATCHES.md "M5b".
  - [x] **liblzma** cross-compiles (scripts/build_lzma_ios.sh).
  - [x] **Boost subset** cross-compiles via a CMake superbuild + ios-cmake (Boost 1.84.0;
        compiled system/filesystem/iostreams/date_time/program_options + header-only
        foreach/ptr_container/format). iostreams built WITH zlib+bzip2 (found in the iOS SDK),
        since innoextract uses `io::zlib_decompressor`/`io::bzip2_decompressor`.
        scripts/build_boost_ios.sh.
  - [x] **libinnoextract.a** cross-compiles, `innoextractMain` exported
        (scripts/build_innoextract_ios.sh + tools/innoextract-ios/{CMakeLists.txt,
        configure.hpp, release.cpp}). Two source patches: main()->innoextractMain(), and a
        TARGET_OS_IPHONE no-op for process.cpp's banned `system()` fallback.
  - [x] **InnoextractBridge.{h,mm}** runs it in-process: stages the installer with the data
        slice named `<base>-1.bin` (copies the small .exe, symlinks the big .bin), runs
        innoextract with `-I` filters, validates Install.mpq, hands the output dir to
        WartoolBridge. Wired into the Xcode project via build/patch_pbxproj.py
        (+InnoextractBridge.mm in Sources, +`-linnoextract -lboost_* -llzma` in OTHER_LDFLAGS).
  - [x] **De-risked vs the real GOG installer** (host innoextract): the `.bin` MUST be
        presented as `<base>-1.bin` (slice naming) or extraction fails; game files extract
        directly into the output dir (Install.mpq, Support/...) = wartool's expected layout.

- [x] **Standard Game / skirmish / Front Lines unit-ident crash FIXED**: generic skirmish +
      Front Lines AIs reference campaign-only unit idents (unit-nomad, unit-yeoman, ...) absent
      from the Battle.net-Edition base data; the engine aborted at `UnitTypeByIdent` (returns a
      reference -> ExitFatal by design). Added `UnitTypeByIdentOrNull` / `CclGetUnitTypeOrNull`
      and routed the data-driven call sites through them so an unknown ident skips with a
      warning instead of aborting: AI command bindings (script_ai.cpp), trigger/condition
      bindings (trigger.cpp incl. the shared TriggerGetUnitType behind GetNumUnitsAt / UnitNear
      / ArmyNear / Kill* / Order*), CreateUnit/TransformUnit/OrderUnit (script_unit.cpp),
      GetPlayerData unit-type counts (script_player.cpp), and the editor palette (editloop/
      edmap). Front Lines now loads (~410 graceful skips, zero fatals); Random Skirmish,
      Skirmish Classic/Modern, For the Motherland all clear. Genuine map-data integrity points
      (the CclUnit loader) left fatal on purpose.
- [x] **Widescreen auto-fit + iPhone resolution menu**: iOS derives a device-aspect logical
      size (height pinned to 480, width from the real window aspect -> ~1040x480 on a 15 Pro)
      so the view fills the screen with no pillarbox; a `GetWindowSize()` Lua binding feeds an
      iPhone-named resolution list into the Options menu. (engine sdl.cpp / script_ui.cpp +
      wargus options.lua.)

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
  - [x] Removed the TEMP _wc2_src headless auto-extract hook from GameViewController.
        runEngine now mirrors engine stdout/stderr to Documents/stratagus_log.txt (on-device
        diagnostics; iOS has no console).
  - [x] GOG installer (.exe/.bin) no longer needs a Mac -> solved by M5b (innoextract ported
        to iOS; the importer unpacks the installer in-process).

## Next
- [x] **M5b tail DONE**: end-to-end GOG import validated on-device (~10s extract -> game);
      OS64 device slices built + staged to Libraries/iphoneos/; innoextract + xz pinned as
      submodules with patches/innoextract.patch; dep builds wired into build_ios.sh; temp
      _wc2_src hook removed. (Committed 43c792e.)
- [ ] **Device build + signing**: real-device run; ship an IPA via a GitHub Release
      (Ad-Hoc / fakesign; testers self-sign with AltStore / Sideloadly / TrollStore).
- [ ] **Q4 desync root-cause** (single-player self-check; disruptive side effects already
      gated to network-only). Open — see GEMINI_QUEUE.md.
- [x] **M6 touch polish** (control-group bar + action buttons + haptics):
  - [x] **On-screen bar** over the SDL window (UIKit overlay, SceneDelegate.m): circular,
        translucent buttons that inject SDL events through the engine's normal input path,
        with a passthrough hit-test so map taps fall through. Centred over the map viewport
        (engine passes the map-area centre fraction, so it tracks the chosen resolution) and
        shown only while a human is actually playing AND no menu is open (engine reports
        eligibility: GetCallbacks()==&GameCallbacks && ThisPlayer is a person).
  - [x] **Control groups** `SET` + `1`-`5`: tap a digit to select a group; `SET` toggles
        assign-mode so the next digit assigns the selection (select = SDL_TEXTINPUT digit ->
        UiSelectGroup; assign = Ctrl+digit -> UiDefineGroup). A three-finger tap shows/hides
        just this cluster (iOS_ToggleOverlay); the action buttons stay put.
  - [x] **Action buttons** (always visible in-game): idle worker (UiFindIdleWorker),
        centre-on-base / cycle town halls (UiCenterOnBase over gold-storing buildings),
        select army (UiSelectArmy = attackers only; workers/harvesters + buildings skipped).
        Buttons post a one-shot request run at the next frame top (Stratagus_TouchAction ->
        TouchRunPendingAction), never re-entrantly mid-event.
  - [x] **Haptics** on touch gestures (tap = light, right-tap / long-press = medium,
        three-finger = rigid, box-select = light, group-assign = success). Build-verified;
        feel pending a real device (the simulator has no Taptic Engine).
  - [x] Magnifier loupe: prototyped then **removed** -- sprites are already large enough on
        the widescreen-fit build, so it was just clutter.
  - [ ] Verify long-press / three-finger / haptics on a real device (user, when sideloading).

## Known issues / watch-list
- Vendored SDL/media under ios-cmake was the main break point; cleared via the patch series
  in PATCHES.md (single-config Makefiles generator, cmake-on-PATH, Classic-Mac/TARGET_OS_MAC
  header guards in zlib & libpng, lua iOS stubs, SDL -Werror, JPEG dropped, Annex-K checks).
- ENABLE_TOUCHSCREEN is vestigial (USE_TOUCHSCREEN unused in src) - not a shortcut.
- SDL 2.0.18+ uses Metal renderer on iOS by default -> app frameworks likely Metal/MetalKit,
  not OpenGLES (confirm at M3).
- Filesystem MCP `create_directory` hangs on this machine; using osascript mkdir as fallback.
- **RESOLVED — Standard Game / skirmish / Front Lines unit-ident crash** (was
  `UnitTypeByIdent: Unknown unitType 'unit-nomad'`, unittype.cpp:768). Fixed via tolerant
  unit-type resolution across the data-driven call sites — see Done.
- **Front Lines maps render ALL-BLACK terrain** (own units/buildings draw, but the ground —
  main view AND minimap — is black; can't even see terrain to place buildings). NOT caused by
  the crash fix and NOT a missing tileset: the summer tileset this map uses is intact
  (scripts/tilesets/wargus/summer.lua, 134 slots; graphics/tilesets/summer/terrain/summer.png
  is 512x768 / 88 KB, same shape as the working winter.png), loads with no errors, and the
  campaign uses the same summer tileset fine. Likely the human player's explored/vision state
  never initialises on these 15-player team maps (human is player 6 via SetPlayerGame2015 /
  AiFrontlines), leaving terrain unrevealed even around the player's own base. Map-specific,
  pre-existing Red-Ribbon FL behaviour. Decisive next test: toggle Fog of War OFF in Options
  and reload Front Lines — if terrain fills in, confirm it's vision/explored-state init; if
  still black, dig into the FL map's player/vision setup. Tracked, non-blocking. See
  GEMINI_QUEUE.md for a write-up.
