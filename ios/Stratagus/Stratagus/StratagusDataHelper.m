//
//  StratagusDataHelper.m
//  Stratagus (iOS)
//

#import "StratagusDataHelper.h"

@implementation StratagusDataHelper

+ (NSString *)documentsDirectory {
    NSArray *paths =
        NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    return [paths firstObject];
}

+ (NSString *)dataWargusDirectory {
    return [[self documentsDirectory] stringByAppendingPathComponent:@"data.Wargus"];
}

+ (NSString *)engineDataDirectory {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *wargus = [self dataWargusDirectory];
    BOOL isDir = NO;
    if ([fm fileExistsAtPath:wargus isDirectory:&isDir] && isDir) {
        return wargus;
    }
    return [self documentsDirectory];
}

+ (BOOL)hasGameData {
    NSFileManager *fm = [NSFileManager defaultManager];

    // The extractor (wartool) writes scripts/wc2-config.lua at the very END of a
    // successful extraction, and the engine's bootstrap (stratagus.lua) Loads it
    // immediately on launch -- so its presence is the reliable "data fully
    // extracted" signal. Checking only for the data.Wargus folder is NOT enough:
    // a tree that's missing this generated config (a partial extract, or a script
    // folder that lost it) would pass and then crash the engine at launch. When
    // it's absent we return NO so the importer runs and regenerates it.
    NSString *cfg = [[self engineDataDirectory]
                     stringByAppendingPathComponent:@"scripts/wc2-config.lua"];
    return [fm fileExistsAtPath:cfg];
}

@end
