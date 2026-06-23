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

---

## Q5 — Minimal Boost-for-iOS for innoextract (M5b, not yet sent)

For on-device GoG `.exe`/`.bin` extraction we plan to port `dscharrer/innoextract` like
wartool. It needs Boost 1.37+ (iostreams/filesystem/program_options subset). Question for
Gemini: smallest Boost subset + cleanest static-arm64 build under leetal/ios-cmake (b2 vs a
CMake superbuild vs header-only-where-possible); liblzma is already cross-compiled
(`scripts/build_lzma_ios.sh`), iconv comes from the iOS SDK.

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
