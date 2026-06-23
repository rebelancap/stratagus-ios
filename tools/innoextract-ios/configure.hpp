/*
 * [stratagus-ios] Hand-authored configure.hpp for the iOS build of innoextract.
 *
 * Upstream generates this from src/configure.hpp.in via CMake feature checks. For a
 * fixed iOS target (arm64, deployment 15.0, AppleClang, libc++) the values are known,
 * so we author it directly instead of running the probes under cross-compilation.
 *
 * Process/spawn features are deliberately 0: iOS forbids fork/exec/posix_spawn at
 * runtime and we only ever extract files, so none of that code is compiled in.
 */
#ifndef INNOEXTRACT_CONFIGURE_HPP
#define INNOEXTRACT_CONFIGURE_HPP

// Console functions
#define INNOEXTRACT_HAVE_ISATTY 1
#define INNOEXTRACT_HAVE_IOCTL 1

// Time functions  (BSD/Darwin provides both)
#define INNOEXTRACT_HAVE_TIMEGM 1
#define INNOEXTRACT_HAVE_GMTIME_R 1

// File functions  (utimensat is available since iOS 11; we target 15)
#define INNOEXTRACT_HAVE_UTIMENSAT 1
#define INNOEXTRACT_HAVE_DYNAMIC_UTIMENSAT 0
#define INNOEXTRACT_HAVE_AT_FDCWD 1
#define INNOEXTRACT_HAVE_UTIMES 1

// Shared functions
#define INNOEXTRACT_HAVE_DLSYM 1

// Endianness  (clang intrinsics; the glibc <byteswap.h> bswap_NN are Linux-only)
#define INNOEXTRACT_HAVE_BUILTIN_BSWAP16 1
#define INNOEXTRACT_HAVE_BUILTIN_BSWAP32 1
#define INNOEXTRACT_HAVE_BUILTIN_BSWAP64 1
#define INNOEXTRACT_HAVE_BSWAP_16 0
#define INNOEXTRACT_HAVE_BSWAP_32 0
#define INNOEXTRACT_HAVE_BSWAP_64 0

// C++11/17 functionality
#define INNOEXTRACT_HAVE_ALIGNOF 1
#define INNOEXTRACT_HAVE_STD_CODECVT_UTF8_UTF16 0
#define INNOEXTRACT_HAVE_STD_UNIQUE_PTR 1

// Optional dependencies
#define INNOEXTRACT_HAVE_DECRYPTION 1
#define INNOEXTRACT_HAVE_LZMA 1
#define INNOEXTRACT_HAVE_ICONV 1
#define INNOEXTRACT_HAVE_WIN32_CONV 0
#define INNOEXTRACT_HAVE_BUILTIN_CONV 0

// Process functions  (intentionally disabled on iOS)
#define INNOEXTRACT_HAVE_POSIX_SPAWNP 0
#define INNOEXTRACT_HAVE_UNISTD_ENVIRON 0
#define INNOEXTRACT_HAVE_FORK 0
#define INNOEXTRACT_HAVE_EXECVP 0
#define INNOEXTRACT_HAVE_WAITPID 0

#endif // INNOEXTRACT_CONFIGURE_HPP
