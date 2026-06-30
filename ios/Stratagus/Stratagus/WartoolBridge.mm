//
//  WartoolBridge.mm
//  Stratagus (iOS)
//
//  Obj-C++ so it can call the C++ entry point wartoolMain() (from libwartool.a)
//  and catch the std::runtime_error that wartool's error() throws on iOS (see
//  the stratagus-gameutils.h patch). main.cpp's main() was renamed to
//  wartoolMain() expressly so we can drive it in-process here.
//

#import "WartoolBridge.h"

#include <string>
#include <stdexcept>

// Defined in libwartool.a (wargus-src/wartool.cpp, renamed from main()).
extern int wartoolMain(int argc, char **argv);

@implementation WartoolBridge

// Copy the Wargus Lua/maps/etc. that ship in the app bundle into the data dir.
// Mirrors the desktop extractor script, which copies the app's
// scripts/campaigns/maps/shaders/contrib into data.Wargus before running wartool.
+ (BOOL)copyBundledAssetsTo:(NSString *)dataDir errorMessage:(NSString **)err
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *assets = [[NSBundle mainBundle] pathForResource:@"WargusAssets" ofType:nil];
    if (assets == nil) {
        if (err) *err = @"Bundled WargusAssets folder is missing from the app.";
        return NO;
    }

    NSError *e = nil;
    if (![fm createDirectoryAtPath:dataDir
       withIntermediateDirectories:YES
                        attributes:nil
                             error:&e]) {
        if (err) *err = [NSString stringWithFormat:@"Could not create %@: %@",
                         dataDir.lastPathComponent, e.localizedDescription];
        return NO;
    }

    for (NSString *sub in @[ @"scripts", @"campaigns", @"maps", @"shaders", @"contrib" ]) {
        NSString *from = [assets stringByAppendingPathComponent:sub];
        NSString *to   = [dataDir stringByAppendingPathComponent:sub];
        if (![fm fileExistsAtPath:from]) {
            continue;
        }
        // Overwrite any prior copy so re-imports start clean.
        [fm removeItemAtPath:to error:nil];
        e = nil;
        if (![fm copyItemAtPath:from toPath:to error:&e]) {
            if (err) *err = [NSString stringWithFormat:@"Failed copying %@: %@",
                             sub, e.localizedDescription];
            return NO;
        }
    }

    // Replicate Wargus's CMake install rules that place certain contrib/ images
    // into graphics/ subdirs (the Lua references them as ui/..., missiles/...).
    if (![self placeContribGraphicsFrom:assets inDataDir:dataDir errorMessage:err]) {
        return NO;
    }
    return YES;
}

// Mirrors wargus-src/CMakeLists.txt install(FILES contrib/... DESTINATION graphics/...).
+ (BOOL)placeContribGraphicsFrom:(NSString *)assets
                       inDataDir:(NSString *)dataDir
                    errorMessage:(NSString **)err
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *contrib = [assets stringByAppendingPathComponent:@"contrib"];

    // file (under contrib/) -> destination subdir (under data.Wargus/)
    NSDictionary<NSString *, NSString *> *placements = @{
        @"red_cross.png"      : @"graphics/missiles",
        @"cross.png"          : @"graphics/ui/cursors",
        @"black_title.png"    : @"graphics/ui",
        @"food.png"           : @"graphics/ui",
        @"health.png"         : @"graphics/ui",
        @"health2.png"        : @"graphics/ui",
        @"mana.png"           : @"graphics/ui",
        @"mana2.png"          : @"graphics/ui",
        @"ore,stone,coal.png" : @"graphics/ui",
        @"score.png"          : @"graphics/ui",
    };

    for (NSString *file in placements) {
        NSString *from = [contrib stringByAppendingPathComponent:file];
        if (![fm fileExistsAtPath:from]) { continue; }
        NSString *destDir = [dataDir stringByAppendingPathComponent:placements[file]];
        [fm createDirectoryAtPath:destDir withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *to = [destDir stringByAppendingPathComponent:file];
        [fm removeItemAtPath:to error:nil];
        NSError *e = nil;
        if (![fm copyItemAtPath:from toPath:to error:&e]) {
            if (err) *err = [NSString stringWithFormat:@"Failed placing contrib %@: %@",
                             file, e.localizedDescription];
            return NO;
        }
    }
    return YES;
}

+ (void)refreshBundledScriptsInDataDir:(NSString *)dataDir
{
    // Re-sync the bundled Lua scripts into the data dir on launch so script-only
    // changes from a new app build (e.g. the iPhone resolution menu) take effect
    // without a full GoG re-extract.
    //
    // CRITICAL: merge file-by-file. The extractor (wartool) GENERATES files into
    // this same scripts/ folder -- notably scripts/wc2-config.lua, which holds
    // wargus.music_extension, wargus.expansion, the font code page and the
    // InGameStrings unit-name table (all derived from the user's extracted data).
    // That file is NOT in the app bundle. So we must overwrite only the files we
    // ship and NEVER remove the whole tree, otherwise we delete wc2-config.lua
    // and the engine crashes at launch (stratagus.lua can't read music_extension).
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *assets = [[NSBundle mainBundle] pathForResource:@"WargusAssets" ofType:nil];
    if (assets == nil) { return; }
    NSString *from = [assets stringByAppendingPathComponent:@"scripts"];
    NSString *to   = [dataDir stringByAppendingPathComponent:@"scripts"];
    if (![fm fileExistsAtPath:from]) { return; }

    NSDirectoryEnumerator<NSString *> *e = [fm enumeratorAtPath:from];
    for (NSString *rel in e) {
        NSString *srcPath = [from stringByAppendingPathComponent:rel];
        NSString *dstPath = [to stringByAppendingPathComponent:rel];
        BOOL isDir = NO;
        [fm fileExistsAtPath:srcPath isDirectory:&isDir];
        if (isDir) {
            [fm createDirectoryAtPath:dstPath withIntermediateDirectories:YES
                           attributes:nil error:nil];
        } else {
            [fm createDirectoryAtPath:[dstPath stringByDeletingLastPathComponent]
          withIntermediateDirectories:YES attributes:nil error:nil];
            [fm removeItemAtPath:dstPath error:nil];   // replace only this one file
            [fm copyItemAtPath:srcPath toPath:dstPath error:nil];
        }
    }
}

+ (BOOL)extractFromSourceDir:(NSString *)sourceDir
                   toDataDir:(NSString *)dataDir
                errorMessage:(NSString **)errorMessage
{
    if (![self copyBundledAssetsTo:dataDir errorMessage:errorMessage]) {
        return NO;
    }

    // Hold the C strings for the duration of the call.
    std::string src = sourceDir.UTF8String;
    std::string dst = dataDir.UTF8String;

    // wartool -r <archive-dir> <dest-dir>   (no -v: skip intro videos)
    char arg0[] = "wartool";
    char arg1[] = "-r";
    char *argv[] = { arg0, arg1, (char *)src.c_str(), (char *)dst.c_str(), NULL };

    int rc = -1;
    try {
        rc = wartoolMain(4, argv);
    } catch (const std::exception &ex) {
        if (errorMessage) *errorMessage = [NSString stringWithUTF8String:ex.what()];
        return NO;
    } catch (...) {
        if (errorMessage) *errorMessage = @"Unknown error during extraction.";
        return NO;
    }

    if (rc != 0) {
        if (errorMessage) *errorMessage =
            [NSString stringWithFormat:@"The extractor exited with code %d.", rc];
        return NO;
    }
    return YES;
}

@end
