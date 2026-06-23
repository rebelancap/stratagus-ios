# [stratagus-ios] Build dscharrer/innoextract as a static library (libinnoextract.a)
# for iOS, callable in-process from the app via innoextractMain() (cli/main.cpp's main()
# renamed). Mirrors tools/wartool-ios.
#
# Paths injected from scripts/build_innoextract_ios.sh:
#   INNO_SRC   - third_party/innoextract                  (its src/ tree + headers)
#   BOOST_INC  - build/boost-install/<slice>/include       (Boost headers)
#   LZMA_INC   - liblzma API headers (third_party/xz/src/liblzma/api)
# zlib.h, bzlib.h and iconv.h come from the iOS SDK sysroot. The hand-authored
# configure.hpp and release.cpp live next to this file. This builds a STATIC lib, so it
# only needs the dependency *headers* to compile; Boost/lzma/iconv/z .a/.tbd are linked
# into the app target, not here.

cmake_minimum_required(VERSION 3.10)
project(innoextract_ios CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

foreach(p INNO_SRC BOOST_INC LZMA_INC)
  if(NOT DEFINED ${p})
    message(FATAL_ERROR "innoextract-ios: required path ${p} not set")
  endif()
endforeach()

# Compile every src/*.cpp except the ones upstream gates off for our config:
#   cli/debug.cpp   -> DEBUG only
#   util/windows.cpp-> WIN32 only
#   util/test.cpp   -> unit-test main()
file(GLOB_RECURSE INNO_SOURCES ${INNO_SRC}/src/*.cpp)
list(REMOVE_ITEM INNO_SOURCES
  ${INNO_SRC}/src/cli/debug.cpp
  ${INNO_SRC}/src/util/windows.cpp
  ${INNO_SRC}/src/util/test.cpp
)

add_library(innoextract STATIC
  ${INNO_SOURCES}
  ${CMAKE_CURRENT_LIST_DIR}/release.cpp
)

# Matches innoextract's own CMake (-DBOOST_SYSTEM_DISABLE_THREADS) and exposes the POSIX
# extensions boost::filesystem / utimensat need in the Darwin headers.
target_compile_definitions(innoextract PRIVATE
  BOOST_SYSTEM_DISABLE_THREADS
  _DARWIN_C_SOURCE
)

target_include_directories(innoextract PRIVATE
  ${INNO_SRC}/src             # innoextract's bare "setup/...", "stream/..." includes
  ${CMAKE_CURRENT_LIST_DIR}   # our hand-authored configure.hpp
  ${BOOST_INC}                # Boost headers
  ${LZMA_INC}                 # <lzma.h>
)
