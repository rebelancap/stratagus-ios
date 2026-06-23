//
//  StratagusDataHelper.h
//  Stratagus (iOS)
//
//  Lightweight checks for whether playable Stratagus/Wargus data has been
//  placed in the app's Documents directory (via the Files app). Full automated
//  extraction of the Warcraft II demo data is a later milestone (M5); for now
//  this just tells the launcher whether to start the engine or prompt the user.
//

#import <Foundation/Foundation.h>

@interface StratagusDataHelper : NSObject

/// Returns the app's Documents directory path.
+ (NSString *)documentsDirectory;

/// Returns Documents/data.Wargus (the on-device Wargus extraction target).
+ (NSString *)dataWargusDirectory;

/// The directory the engine should be launched from (cwd): data.Wargus if it
/// exists, otherwise Documents. The engine loads scripts/stratagus.lua relative
/// to this.
+ (NSString *)engineDataDirectory;

/// YES if Documents appears to contain a Stratagus data tree (scripts/, a
/// data.* mod folder, or a wargus/ folder).
+ (BOOL)hasGameData;

@end
