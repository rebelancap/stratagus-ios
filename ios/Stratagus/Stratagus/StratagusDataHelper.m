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
    NSString *docs = [self documentsDirectory];

    // Accept any of a few plausible data layouts. The engine's bootstrap looks
    // for scripts/stratagus.lua relative to its data path; Wargus extraction
    // produces a data.Wargus / wargus tree.
    NSArray<NSString *> *markers = @[
        @"scripts/stratagus.lua",
        @"scripts",
        @"data.Wargus",
        @"wargus",
    ];

    for (NSString *m in markers) {
        NSString *p = [docs stringByAppendingPathComponent:m];
        BOOL isDir = NO;
        if ([fm fileExistsAtPath:p isDirectory:&isDir]) {
            return YES;
        }
    }
    return NO;
}

@end
