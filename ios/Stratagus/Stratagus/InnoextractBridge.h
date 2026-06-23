//
//  InnoextractBridge.h
//  Stratagus (iOS)
//
//  Objective-C facade over dscharrer/innoextract (compiled into libinnoextract.a).
//  Unpacks a GOG Warcraft II installer (Inno Setup .exe + .bin) on-device, in-process,
//  producing a folder that directly contains Install.mpq + Support/ — i.e. exactly the
//  layout WartoolBridge consumes. Chained before WartoolBridge for the no-Mac GOG path.
//

#import <Foundation/Foundation.h>

@interface InnoextractBridge : NSObject

/// Runs innoextract synchronously (call off the main thread).
///   exePath - the GOG "setup_*.exe".
///   binPath - the GOG "setup_*.bin" data slice. innoextract derives slice names as
///             "<exe-base>-1.bin", so the bridge stages it under that name internally.
///   outDir  - destination; on success directly contains Install.mpq + Support/ (+ the
///             War2*.mpq archives), ready to pass to WartoolBridge as its sourceDir.
/// Returns YES on success. On failure returns NO and sets *errorMessage.
+ (BOOL)extractInstallerExe:(NSString *)exePath
                        bin:(NSString *)binPath
                      toDir:(NSString *)outDir
               errorMessage:(NSString **)errorMessage;

/// Convenience: given a folder the user picked, locate a single "setup_*.exe" + its
/// "setup_*.bin" inside it. Returns YES and fills *exeOut/*binOut, else NO.
+ (BOOL)findInstallerInFolder:(NSString *)folder
                      exePath:(NSString **)exeOut
                      binPath:(NSString **)binOut;

@end
