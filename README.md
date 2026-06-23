# Stratagus for iOS

Warcraft II (**Wargus**) on iOS, running the [Stratagus](https://github.com/Wargus/stratagus)
engine. Single-player is playable: touch + gesture controls, on-screen keyboard, and saves
visible in the Files app.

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

## Game data

Bring your own Warcraft II data (GOG/CD installer). Blizzard assets are **not** included
and must never be committed.

## Updating upstream

```sh
cd engine && git fetch origin && git checkout <newer-sha>   # rebuild; resolve any patch conflicts
```

Toolchain: Xcode 26.5 (iOS 26 SDK), CMake 4.x, Apple Silicon.
