/*
 * [stratagus-ios] Hand-authored release.cpp for the iOS build of innoextract.
 *
 * Upstream generates this from src/release.cpp.in via CMake, pulling the version and
 * commit id from the VERSION file + git. These strings are only used for --version /
 * --license console output, which we never invoke in-process, so fixed values from the
 * pinned upstream VERSION file are fine.
 */
#include "release.hpp"

const char innoextract_name[] = "innoextract";

const char innoextract_version[] = "innoextract 1.10-dev (stratagus-ios)";

const char innosetup_versions[] = "Inno Setup 1.2.10 to 6.3.3";

const char innoextract_bugs[] = "https://innoextract.constexpr.org/issues";

const char innoextract_copyright[] = "Copyright (C) 2011-2025 Daniel Scharrer and contributors";

const char innoextract_license[] =
    "This software is provided 'as-is', without any express or implied warranty.";
