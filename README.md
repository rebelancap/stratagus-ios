# Stratagus for iOS

Warcraft II (**Wargus**) on iOS, running the [Stratagus](https://github.com/Wargus/stratagus)
engine. Single-player and local-network multiplayer are playable: touch + gesture controls,
on-screen keyboard, and saves visible in the Files app.

## Installation

Recommended method: [SideStore](https://sidestore.io)

**Add the SideStore source** — Stratagus auto-updates when new versions ship:

| Device | Source | Source URL |
| --- | --- | --- |
| iPhone / iPad | All ports | `https://raw.githubusercontent.com/rebelancap/all-ports/main/apps-ios.json` |

In SideStore / AltStore: *Sources → **+** → paste the URL*, then install Stratagus.

Other options:
- AltStore
- Sideloadly
- TrollStore

## Game data

Bring your own **Warcraft II: Battle.net Edition** files — the app ships no game data. On
first launch you get an import screen: put the files somewhere the Files app can reach
(iCloud Drive, On My iPhone, or a USB drive), tap **Import**, and pick a **folder**
containing **either**:

- **The GOG offline installer** — both parts together: a `setup_warcraft_ii_….exe`
  (~1 MB) and its data slice `setup_warcraft_ii_….bin` (~700 MB), as downloaded via GOG's
  “offline backup game installers.” The app unpacks them on-device with innoextract (a few
  minutes).
- **Already-extracted data** — a folder holding `Install.mpq` and the `Support/` folder
  (e.g. extracted earlier on a PC). This skips the unpack step.

The importer treats any single `.exe` + `.bin` pair in the folder as the installer, so keep
only those two files there. Everything runs on-device; intro videos
are skipped and music is kept as WAV.

## Touch controls

| Gesture | Action |
| --- | --- |
| One-finger tap | Select, or press a button (left-click) |
| One-finger drag | Box-select units — in build mode, drag the building to place it |
| One-finger double-tap | Select all visible units of that type |
| One-finger long-press | Right-click: move / attack / cancel |
| Two-finger tap | Right-click: move / attack / cancel |
| Two-finger drag | Pan the map |
| Three-finger tap | Show/hide the on-screen control bar |

The **control bar** (three-finger tap to toggle) holds your control groups plus quick
buttons for idle worker, centre-on-base, and select-army. It shows only while a game is
running. The **on-screen keyboard** appears automatically when you tap a text field (player
name, save name, chat, server address); its **Done** button or **Return** dismisses it.

## Multiplayer

Local-network games work over Wi-Fi: **Multiplayer → Create Game** to host, and
**Join Local Game** on another device to find it.

> **Auto-discovery needs a paid Apple Developer account.** Hosted games appear in *Join
> Local Game* automatically only when the app is signed with the multicast entitlement,
> which is granted to paid accounts only. If you sideloaded with a **free** Apple ID,
> discovery won't work — use **Add server** in *Join Local Game* to type the host's IP
> directly (the host can find it in iOS Settings → Wi-Fi → info icon next to the network).
> Manual IP join works on any account.

## Structure

Upstream stays pristine — `engine` and `wargus-src` are submodules pinned to clean Wargus
commits, and all iOS changes live as diffs in `patches/`, applied at build time.

```
engine/        submodule → Wargus/stratagus  (+ its own third-party deps/SDL submodule)
wargus-src/    submodule → Wargus/wargus
patches/       iOS diffs, applied onto the clean submodules by the build
ios/           Xcode app: touch layer, app shell, icon, bundled Wargus data
scripts/       build + patch apply/export
third_party/   ios-cmake toolchain
docs/          status, architecture, notes
```

## Build

```sh
git clone --recursive https://github.com/rebelancap/stratagus-ios.git
cd stratagus-ios
scripts/build_host_tolua.sh             # host tolua++ generator (one-time)
scripts/build_ios.sh SIMULATORARM64     # applies patches, cross-compiles engine + deps
# then open ios/Stratagus/Stratagus.xcodeproj, build & run
```

`build_ios.sh` auto-applies `patches/`. After editing the engine C++, run
`scripts/export_patches.sh` to fold your changes back into the patch files.

## Updating upstream

```sh
cd engine && git fetch origin && git checkout <newer-sha>   # rebuild; resolve any patch conflicts
```

Toolchain: Xcode 26.5 (iOS 26 SDK), CMake 4.x, Apple Silicon.
