# Gemini hand-off log

Hard problems summarized for Gemini, plus answers and how they were reconciled with the
actual Stratagus source. Keep appending as new blocks.

---

## Q1 — Cross-compiling vendored deps to iOS (answered)

**Asked:** Do Stratagus's vendored SDL2/SDL2_image/SDL2_mixer + media libs build cleanly
under leetal/ios-cmake, or do they assume desktop? Best static-link recipe; which optional
libs to drop first?

**Gemini's answer (useful, lightly wrong on names):**
- They will NOT build out of the box; key traps:
  - `dlopen` codec loading in SDL2_image / SDL2_mixer must be forced static on iOS.
  - tolua++ must be a host binary (matches `STRATAGUS_HOST_TOLUAPP`).
  - OpenMP isn't supported by Apple clang -> disable.
- Drop first: Theora, FluidSynth/MIDI, MikMod/ModPlug, MP3. Keep zlib/png/ogg/vorbis/Lua.
- Two-pass build; force `BUILD_SHARED_LIBS=OFF`; set SDL satellite `*_SHARED=OFF`.
- Post-link: add iOS frameworks (UIKit, OpenGLES, CoreAudio, AudioToolbox, CoreGraphics,
  QuartzCore); ensure `<SDL_main.h>` in the main() file; link SDL2main before SDL2.

**Corrections after reading the real CMake (important):**
- Stratagus option names are `WITH_*`, not `ENABLE_*`:
  use `-DWITH_THEORA=OFF -DWITH_OPENMP=OFF -DWITH_MNG=OFF -DWITH_BZIP2=OFF`
  (`-DENABLE_THEORA` etc. are silently ignored).
- `ENABLE_FLUIDSYNTH` / `ENABLE_MIKMOD` do **not** exist in Stratagus; those are decided in
  the vendored SDL_mixer sub-build (third-party/SDL_mixer) via `SDL2MIXER_*` flags.
- The host generator target is **`toluapp`**, not `tolua++` (`cmake --build . --target toluapp`).
- Vendored deps are a git submodule (Wargus/dependencies) at engine/third-party — must be
  initialized or none of the `BUILD_VENDORED_*` paths work.
- CMake 4.x concern is moot: all vendored subdirs declare min >= 3.5.
- The dlopen/static advice and the frameworks/SDL_main advice are correct and adopted.

These corrections are baked into `scripts/build_ios.sh`.

---

## Q2 — (open) Engine link surface for the iOS app target

Once `stratagus_lib` + dep `.a`s exist, what is the exact link line for the app? Gemini's
framework list is a starting point. Confirm whether SDL2 on iOS pulls Metal vs OpenGLES
(SDL 2.0.18+ defaults to Metal renderer on iOS) and adjust frameworks accordingly
(Metal, MetalKit instead of OpenGLES). Will resolve empirically at M3.

## Q3 — (open, the real design problem) RTS touch UX

Not yet sent. See docs/CONTROLS.md for the v1 scheme to pressure-test with Gemini once the
engine boots in the simulator.

---

## Q4 — Single-player "Network out of sync" desync on iOS/arm64 (OPEN — needs root-cause)

**Symptom.** In a *single-player* Wargus/Stratagus game on iOS (arm64, both simulator and to
be confirmed on device), the engine repeatedly fires "Network out of sync", which pauses the
game (`SetGamePaused(true)`) and writes a `desync_savegame_<idx>_<epoch>.sav` every ~5 s.
There is no network peer — it's a solo skirmish vs the computer AI.

**Why this code even runs in single player.** `NetworkOnStartGame()` keeps the command-queue
+ sync machinery active in single player "for determinism in replays" and sets
`NetworkLag = 1` (vs 10 for real network). So a `MessageSync` command is queued each cycle
and later executed by `NetworkExecCommand_Sync()`, which compares a queued hash/seed against
a locally-sampled one.

**The comparison (network.cpp).**
- `NetworkSendCommands(C + lag)` runs at game cycle `C`. When there are no real player
  commands it queues a `CNetworkCommandSync` into slot `(C+lag)&0xFF` with
  `nc.syncHash = SyncHash`, `nc.syncSeed = SyncRandSeed` (current values at cycle `C`),
  `Time = C+lag`. Immediately after, **in the same call**, it writes
  `NetworkSyncHashs[(C+lag)&0xFF] = SyncHash` and `NetworkSyncSeeds[(C+lag)&0xFF] =
  SyncRandSeed` — i.e. the array sample and the queued command are written from the *same
  variables at the same instant*.
- `NetworkExecCommand_Sync()` runs at exec cycle `C+lag` (= current `GameCycle`). It reads
  `localHash = NetworkSyncHashs[GameCycle & 0xFF]` and `syncHash = nc.syncHash` (deserialized
  from the queued command) and flags a desync if they differ.

**Why it should be impossible in single player (my analysis):**
1. The queued `nc.syncHash` and the array `NetworkSyncHashs[slot]` are assigned from the same
   `SyncHash` value on adjacent lines (no mutation between) → identical at write time.
2. Slot `(C+lag)&0xFF` is written at cycle `C` and read at cycle `C+lag`; the next writer of
   that slot index is cycle `C+256` (lag < 256), so no overwrite happens in the interim.
3. `SyncHash` (action/actions.cpp ~L747: `SyncHash = (SyncHash<<5)|(SyncHash>>27); SyncHash
   ^= orders…; SyncHash ^= unit.Refs<<3`) and `SyncRandSeed` (util.cpp LCG: `seed = seed *
   (0x12345678*4+1) + 1`) are fully deterministic on one machine.
4. `CNetworkCommandSync::Serialize/Deserialize` is symmetric `serialize32`/`deserialize32`
   of two `uint32`s, so the round-trip through the command queue is lossless on a single
   machine *regardless of endianness*.

So analytically `syncHash == localHash` and `syncSeed == localSeed` must always hold in
single player — yet empirically the mismatch fires continuously.

**Interim handling (this fork).** `NetworkExecCommand_Sync` now keeps the detection AND the
diagnostic logging (a one-time first-desync dump via `DumpSyncDebugCycleHistory` + a
throttled `[single-player sync]` heartbeat) but gates the disruptive side effects — banner,
pause, `desync_savegame` autosave, per-cycle error spam — behind `IsNetworkGame()`. Tagged
`[stratagus-ios patch]`. This stops the UX harm without hiding the divergence, so the actual
values can be captured from the log next run.

**Questions for Gemini:**
1. On a single machine, what could make `NetworkSyncHashs[slot]` (sampled at send) differ
   from the `MessageSync` command's deserialized `syncHash` (queued in the same call at the
   same cycle), given they come from the same variable? Slot-aliasing, lag/`FixValues()`
   interaction (`FixValues` bumps `NetworkLag` to `max(lag, 2*gameCyclesPerUpdate)` — does
   the lag used when *queuing* ever differ from the lag used when *sampling/reading*?),
   re-entrancy, or `SyncHash` being mutated by rendering/UI between the two reads?
2. Is this a known upstream Wargus/Stratagus issue on *any* platform (does vanilla x86-64
   desktop single-player also emit `desync_savegame` files, i.e. is the self-check simply
   buggy), or is it arm64/iOS-specific (e.g. `SyncHash`/`SyncRandSeed` fed by something
   nondeterministic — uninitialized padding, pointer/`Refs` values, `long` width, signed
   shift UB in the `SyncHash` rotate)?
3. The `SyncHash` rotate `(SyncHash<<5)|(SyncHash>>27)` on `unsigned` — any UB / width issue
   on LP64 arm64 that desktop ILP32-ish assumptions hid? `SyncHash` is declared `unsigned`
   (32-bit) — is anything mixing it with `unsigned long` (`GameCycle`) in a way that diverges
   between queue-time and exec-time?
4. What's the minimal instrumentation to capture the divergence cleanly — log
   `(GameCycle, slot, queued syncHash, localHash, queued syncSeed, localSeed, NetworkLag,
   gameCyclesPerUpdate)` at the first 3 mismatches and diff them?

Key files: `engine/src/network/network.cpp` (`NetworkSendCommands`, `NetworkExecCommands`,
`NetworkExecCommand_Sync`, `NetworkOnStartGame`, `CNetworkParameter::FixValues`),
`engine/src/action/actions.cpp` (~L747 SyncHash), `engine/src/stratagus/util.cpp` (SyncRand),
`engine/src/include/net_message.h` + `engine/src/network/net_message.cpp` (CNetworkCommandSync).

**Empirical update (iOS arm64 simulator, current build — captured via on-device log).**
The engine's stdout/stderr are now routed to a file in the app container
(`Documents/stratagus_log.txt`) for reliable capture (simctl `--console` drops long sessions).
Findings:
- **Single-player CAMPAIGN (Orc, mission 1)**, played actively ~1+ min (resource gathering,
  unit training 4/5 -> 6/9 food, fog-of-war reveal): **NO desync at all.** The first-desync
  branch logs unconditionally, so its absence is definitive — the self-check stayed in sync the
  entire time. The reported "fires every ~5s in single player" does **not** reproduce in the
  campaign path on this build.
- **Single-player STANDARD GAME (random-skirmish map)** can't currently be tested for desync:
  it fatally exits during map load at `UnitTypeByIdent: Unknown unitType 'unit-nomad'`
  (unittype.cpp:768) before any cycle runs — the random-map generator references units the
  Battle.net-Edition data set doesn't define. (Separate crash bug; tracked in STATUS.)
- The title-screen attract demo runs the simulation but not the network/sync machinery (no
  `NetworkOnStartGame`), so it never desyncs.
**Revised question for Gemini:** since it no longer reproduces in campaign, was the original
desync **specific to the random-skirmish / custom-map path** (different player/AI setup, the map
generator), and/or could the single-player side-effect gating change have incidentally shifted
the timing that triggered it? What single-player setup most reliably reproduces it for capture?
The theoretical questions above still stand for whenever a live mismatch is recaptured — the log
now records `(GameCycle, slot, queued vs local hash/seed, lag)` + `DumpSyncDebugCycleHistory`
automatically the first time it fires.

---

## Q5 — Boost-for-iOS for in-process innoextract (M5b, RESOLVED)

**Resolution (option 2 — Boost CMake superbuild via ios-cmake).** Pinned **Boost 1.84.0**
(the GitHub release tarball, which ships the modular CMakeLists; the archives.boost.io unified
tarball does NOT), `-DBOOST_INCLUDE_LIBRARIES=` the 5 compiled libs **plus header-only
`foreach;ptr_container;format`** (the superbuild only installs headers for listed libs + their
deps), `BUILD_SHARED_LIBS=OFF`, same ios-cmake toolchain. Built clean for both slices. See
`scripts/build_boost_ios.sh` + PATCHES.md [M5b].
**Correction to the analysis below:** the claim that innoextract uses *no*
`boost::iostreams::zlib/bzip2` filters was WRONG — it uses `io::zlib_decompressor` and
`io::bzip2_decompressor` (the `io::` alias hid them from a naive grep), so Boost.Iostreams had
to be built **with** zlib+bzip2 (`find_package` resolved them against the iOS SDK), not without.
`date_time` is effectively header-only (its compiled `.a` is ~empty) but harmless to keep.
`_DARWIN_C_SOURCE` was needed; `utimensat` is used statically (dynamic path off). No
`program_options` RTTI/exception issues on arm64.

## Q5 (original write-up) — Boost-for-iOS for in-process innoextract

**Goal.** Port `dscharrer/innoextract` (commit `6e9e34e`, Feb 2025, C++17) to run **in-process**
on iOS arm64 so a GOG Warcraft II installer (`setup_*.exe` + `.bin`) can be unpacked on the
phone with no Mac, then fed to our already-working in-process `wartool`. The blocker is Boost:
we need a small set of **static arm64 Boost libs for iOS** (both the device `iPhoneOS` slice
and the `arm64 iPhoneSimulator` slice).

**Exactly what innoextract needs (from reading its source, not guessing):**
- `find_package(Boost REQUIRED COMPONENTS iostreams filesystem date_time system program_options)`
  — so **5 compiled libs**. Everything else it uses (`range`, `foreach`, `algorithm`,
  `lexical_cast`, `format`, `ptr_container`, `unordered_map`, `make_shared`, `integer`, ...)
  is **header-only**.
- **`iostreams` is used only for the framework** (`file_descriptor_source/sink`,
  `multichar_input_filter`, `symmetric_filter`, `chain`, `restrict`) — **no
  `boost::iostreams::zlib/bzip2/lzma` filters anywhere in src/**. innoextract drives
  zlib + liblzma itself. So Boost.Iostreams can (should) be built **without** zlib/bzip2/lzma
  support, removing those cross-compile deps entirely.
- **`program_options` is used in exactly one file** (`cli/main.cpp`). We keep `main()` (renamed
  to `innoextractMain`, argv fed in-process like wartool), so program_options stays — but it's
  isolated and a candidate to drop later if it's troublesome.
- `date_time` is referenced lightly (2 includes, timestamps) — **is it header-only in modern
  Boost so we can drop it from the compiled set?**
- innoextract defines `-DBOOST_SYSTEM_DISABLE_THREADS`. iconv/zlib/bzip2 come from the iOS SDK;
  **liblzma is already cross-compiled** (`scripts/build_lzma_ios.sh`, builds clean).

**Our existing toolchain.** Everything else in this port cross-compiles with **leetal/ios-cmake**
(`-DPLATFORM=OS64` / `SIMULATORARM64`, `-DDEPLOYMENT_TARGET=15.0`, BITCODE off, no ARC,
`-G "Unix Makefiles"`, static libs). Host CMake is **4.3.3** (note: CMake 4.x removed the old
`FindBoost`; innoextract already sets `CMP0167`). Host has Boost 1.90 headers for reference.

**The question.** What's the **least-painful, reproducible** way (single dev, no CI) to produce
those static arm64 iOS Boost libs for both slices? Compare:
1. **Boost `b2`** with a hand-written `user-config.jam` (toolset clang/darwin, `target-os=iphone`,
   `architecture=arm`, per-slice `-isysroot` for iPhoneOS vs iPhoneSimulator, `-arch arm64`,
   `-mios-version-min`/`-mios-simulator-version-min`, `link=static runtime-link=shared
   threading=single`, `--with-system/filesystem/iostreams/date_time/program_options`). Want the
   exact jam + invocation and the known gotchas (sim vs device sysroot in one tree, the
   `-sNO_COMPRESSION`/`-sNO_ZLIB`/`-sNO_BZIP2`/`-sNO_LZMA` knobs for iostreams, single-arch).
2. **Boost's own CMake superbuild** (`-DBOOST_INCLUDE_LIBRARIES="system;filesystem;iostreams;
   date_time;program_options"`, `-DBUILD_SHARED_LIBS=OFF`) driven by **the same ios-cmake
   toolchain** — most consistent with the rest of our build. Does this cross-compile cleanly for
   these 5 at Boost 1.88/1.90? Which CMake vars disable iostreams' zlib/bzip2/lzma probing? Any
   libs that try to run host binaries or need `RUN_TESTS=OFF`?
3. **Prebuilt Boost-for-iOS** (e.g. Apple-Boost-BuildScript / faithfcomdev) — trustworthy and
   pinnable, or more trouble than it's worth?

Which do you recommend, with a **pinned Boost version** known-good against innoextract `6e9e34e`
under CMake 4.x? Plus confirm the small things: can we drop `date_time` (header-only)?; does
`filesystem` on iOS need `_DARWIN_C_SOURCE` / dynamic `utimensat` (innoextract has
`USE_DYNAMIC_UTIMENSAT`)?; any `program_options` exception/RTTI issues on iOS arm64?

(Boost source is too big to vendor; plan is a pinned download + build script, source gitignored,
libs emitted to `build/boost-libs/<slice>/` + a headers dir — same shape as `build_lzma_ios.sh`.)

---

## Q6 — iOS multiplayer: long freeze on "Join", and is the lobby server alive? (resolved)

**Asked.** On iOS, entering the online multiplayer lobby froze the app for 1-2 minutes before
failing. Is this an iOS/arm64 networking bug, and is the Stratagus metaserver still up?

**Findings (Gemini + Stratagus Discord).**
- The freeze was **ours**: `NetConnectTCP` (net_lowlevel.cpp) did a **blocking** `connect()`
  on the main thread, and `online_service.cpp` looped 30x over it assuming a non-blocking
  socket. Against an unreachable host that's a full ~1-2 min SYN timeout with the UI frozen.
  Fixed with a non-blocking + `select()`-bounded (3 s) connect — see PATCHES.md item 17.
- The lobby server itself, `network.stratagus.de:6112` (the `OnlineServer` default in
  `wargus-src/scripts/stratagus.lua`), is **down server-side** — port 6112 refused from
  multiple networks. Confirmed canonical-and-down via the Stratagus Discord; Gemini concurred
  there is **no active public alternative** metaserver, and that Wargus multiplayer in practice
  is **direct-IP / LAN** (`Multiplayer -> Join -> <IP>`).

**Resolution.** Closed. Nothing more to do on the client beyond the non-blocking connect. The
online lobby stays unusable until/unless upstream restores the metaserver; direct-IP MP works
today. Could later expose a way to repoint `OnlineServer` if a community server appears.

---

## Q7 — (open) Front Lines custom maps render ALL-BLACK terrain (vision/explored-state?)

**Context.** Wargus (Warcraft II data) on the Stratagus engine, ported to iOS. Single-player
works: the campaign and the simple skirmish maps render terrain correctly, with fog of war.

**Symptom.** The "Front Lines" custom scenarios (Red-Ribbon 2015 mod; e.g.
`maps/fl/(8)rockfort-arena.smp` + `.sms`) load and play, but **all terrain is black** — both
the main viewport and the minimap. The player's own units and buildings draw normally on top
of the black; you cannot see the ground even around your own base, so you can't tell where to
place buildings.

**What it is NOT (ruled out by inspection):**
- Not the recent crash fix (that only made unknown unit-idents non-fatal; touches no render code).
- Not a missing/corrupt tileset. The map does `LoadTileModels("scripts/tilesets/summer.lua")`
  -> `Load("scripts/tilesets/wargus/summer.lua")` (134 tile slots) -> image
  `graphics/tilesets/summer/terrain/summer.png` = 512x768, 88 KB, valid, **same shape as the
  working winter.png** (512x768, 85 KB). Loads with zero errors in the log.
- Not fog-of-war-globally-broken: the campaign AND the simple skirmish maps (Skirmish
  Classic/Modern, For the Motherland) all run with RevealMap=0 (fog on) and render terrain fine.
  A winter-tileset skirmish map renders perfectly. Only these Front Lines maps are black.

**The map's setup (suspected cause).** `(8)rockfort-arena` is 96x128 with **15 players**
(`DefinePlayerTypes("computer" x6, "person"(idx 6), "computer" x8)`), `PresentMap("",1,96,128,3)`.
Each player is configured by a mod helper `SetPlayerGame2015(idx, race, ai, faction, gold, wood,
oil, x1,y1,x2,y2,x3,y3, teamLikeNum)` plus `SetupPlayer` / `SetAiType` / `AiFrontlines_2015`.
The **human is player index 6** (`SetPlayerGame2015(6,"man","surprise","Blue",50000,...,95,127,...)`)
starting at the bottom-right corner — which matches the screenshot (base bottom-right, rest black).

**Hypothesis.** The human player's initial **explored/visible (vision) state** is never marked,
so every tile stays "unexplored" (black) even where the player has units — own units always draw
regardless of explored state, which is exactly what we see. Something about this 15-player team
setup (human at a high index, mod-driven SetPlayerGame2015/AiFrontlines, possibly ChangeUnitsOwner
or a non-default ThisPlayer / shared-vision arrangement) prevents the start-of-game sight marking
that simpler maps (human = player 0) get for free.

**Questions for Gemini.**
1. In the Stratagus engine, what exactly marks a player's *initial* explored/visible tiles at
   game start? (The path through `MapSight` / `MapMarkTileSight` / `UpdateFogOfWarChange` /
   `CPlayer`/`CUnit` sight on placement, and where `ThisPlayer` + `Map.NoFogOfWar` feed in.)
2. Why would a map where the human is a **high player index (6) in a 15-player team scenario**
   fail to reveal terrain around the human's own starting units, when single-human maps work?
   Is `ThisPlayer` / start-view / shared-vision assignment the likely culprit, and what's the
   decisive thing to log/check (e.g. is `ThisPlayer` actually set to player 6; do player 6's
   units call `MapMarkUnitSight` at placement; is `Map.Fields[].Visible[6]` ever set)?
3. Is there a known quirk where Wargus custom-map scripts (SetPlayerGame2015 et al.) must
   explicitly call something (e.g. `SetStartView`, reveal, or a per-player vision init) that the
   stock map generator does implicitly?

(Reproduces 100% on `maps/fl/(8)rockfort-arena`. Decisive local test queued: toggle Fog of War
OFF in Options and reload — if terrain fills, it's vision/explored-state init; if still black,
it's deeper in the FL map's player setup.)
