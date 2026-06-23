# [stratagus-ios] Build Wargus's wartool data extractor as a static library
# (libwartool.a) for iOS, callable in-process from the app via wartoolMain().
#
# Paths are injected from scripts/build_wartool_ios.sh:
#   WARGUS_SRC      - wargus-src/                       (wartool.cpp, pud.cpp, xmi2mid.cpp, headers)
#   ENGINE_SRC      - engine/                           (gameheaders/stratagus-gameutils.h)
#   PNG_INCLUDE_SRC - libpng source dir                 (png.h, pngconf.h)
#   PNG_INCLUDE_GEN - libpng build dir                  (generated pnglibconf.h)
# StormLib headers come from $WARGUS_SRC/StormLib/src; zlib.h + bzlib.h from the iOS SDK.

cmake_minimum_required(VERSION 3.10)
project(wartool_ios CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

foreach(p WARGUS_SRC ENGINE_SRC PNG_INCLUDE_SRC PNG_INCLUDE_GEN)
  if(NOT DEFINED ${p})
    message(FATAL_ERROR "wartool-ios: required path ${p} not set")
  endif()
endforeach()

add_library(wartool STATIC
  ${WARGUS_SRC}/pud.cpp
  ${WARGUS_SRC}/wartool.cpp
  ${WARGUS_SRC}/xmi2mid.cpp
  ${CMAKE_CURRENT_LIST_DIR}/rip_music_ios.cpp
)

# USE_STORMLIB enables the MPQ (Battle.net/GoG) extraction path in wartool.
target_compile_definitions(wartool PRIVATE USE_STORMLIB)

target_include_directories(wartool PRIVATE
  ${WARGUS_SRC}
  ${WARGUS_SRC}/StormLib/src
  ${ENGINE_SRC}/gameheaders
  ${PNG_INCLUDE_SRC}
  ${PNG_INCLUDE_GEN}
)
