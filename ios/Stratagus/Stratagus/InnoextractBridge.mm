//
//  InnoextractBridge.mm
//  Stratagus (iOS)
//
//  Obj-C++ so it can call innoextract's C++ entry point innoextractMain() (from
//  libinnoextract.a) and catch the std::exception it may throw. cli/main.cpp's main()
//  was renamed to innoextractMain() expressly so we can drive it in-process here, the
//  same pattern as WartoolBridge / wartoolMain.
//

#import "InnoextractBridge.h"

#include <string>
#include <vector>
#include <stdexcept>

// Defined in libinnoextract.a (innoextract/src/cli/main.cpp, renamed from main()).
extern int innoextractMain(int argc, char **argv);

@implementation InnoextractBridge

+ (BOOL)findInstallerInFolder:(NSString *)folder
                      exePath:(NSString **)exeOut
                      binPath:(NSString **)binOut
{
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray<NSString *> *entries = [fm contentsOfDirectoryAtPath:folder error:nil];
    NSString *exe = nil, *bin = nil;
    for (NSString *name in entries) {
        NSString *ext = name.pathExtension.lowercaseString;
        if ([ext isEqualToString:@"exe"] && exe == nil) {
            exe = [folder stringByAppendingPathComponent:name];
        } else if ([ext isEqualToString:@"bin"] && bin == nil) {
            bin = [folder stringByAppendingPathComponent:name];
        }
    }
    if (exe && bin) {
        if (exeOut) *exeOut = exe;
        if (binOut) *binOut = bin;
        return YES;
    }
    return NO;
}

+ (BOOL)extractInstallerExe:(NSString *)exePath
                        bin:(NSString *)binPath
                      toDir:(NSString *)outDir
               errorMessage:(NSString **)errorMessage
{
    NSFileManager *fm = [NSFileManager defaultManager];

    // innoextract derives data-slice names from the .exe base as "<base>-1.bin". The
    // GOG download names it "<base>.bin", so stage a dir with the names it expects.
    NSString *exeBase = exePath.lastPathComponent.stringByDeletingPathExtension;
    NSString *staging = [NSTemporaryDirectory() stringByAppendingPathComponent:
                         [@"inno-" stringByAppendingString:[[NSUUID UUID] UUIDString]]];
    [fm removeItemAtPath:staging error:nil];

    NSError *e = nil;
    if (![fm createDirectoryAtPath:staging withIntermediateDirectories:YES attributes:nil error:&e]) {
        if (errorMessage) *errorMessage =
            [NSString stringWithFormat:@"Could not create staging folder: %@", e.localizedDescription];
        return NO;
    }

    NSString *stagedExe = [staging stringByAppendingPathComponent:
                           [exeBase stringByAppendingPathExtension:@"exe"]];
    NSString *stagedBin = [staging stringByAppendingPathComponent:
                           [exeBase stringByAppendingString:@"-1.bin"]];

    // The .exe (860 KB) is read repeatedly for headers -> copy it in. The .bin (~700 MB)
    // is read once, sequentially -> symlink it to avoid a slow on-device copy, falling
    // back to a copy if the sandbox refuses the symlink.
    if (![fm copyItemAtPath:exePath toPath:stagedExe error:&e]) {
        if (errorMessage) *errorMessage =
            [NSString stringWithFormat:@"Could not stage installer: %@", e.localizedDescription];
        [fm removeItemAtPath:staging error:nil];
        return NO;
    }
    if (![fm createSymbolicLinkAtPath:stagedBin withDestinationPath:binPath error:&e]) {
        if (![fm copyItemAtPath:binPath toPath:stagedBin error:&e]) {
            if (errorMessage) *errorMessage =
                [NSString stringWithFormat:@"Could not stage data slice: %@", e.localizedDescription];
            [fm removeItemAtPath:staging error:nil];
            return NO;
        }
    }

    [fm createDirectoryAtPath:outDir withIntermediateDirectories:YES attributes:nil error:nil];

    // innoextract -e -d <outDir> -m -I Install.mpq -I War2Dat.mpq -I War2Patch.mpq -I Support <exe>
    // (-m skips temp files; the -I filters keep us from extracting ~30 MB of Windows
    //  binaries/redists we don't need. Output lands directly in <outDir>.)
    std::string sOut = outDir.UTF8String;
    std::string sExe = stagedExe.UTF8String;
    std::vector<std::string> args = {
        "innoextract", "-e", "-d", sOut, "-m",
        "-I", "Install.mpq", "-I", "War2Dat.mpq", "-I", "War2Patch.mpq", "-I", "Support",
        sExe,
    };
    std::vector<char *> argv;
    argv.reserve(args.size() + 1);
    for (std::string &a : args) argv.push_back(const_cast<char *>(a.c_str()));
    argv.push_back(nullptr);

    int rc = -1;
    try {
        rc = innoextractMain((int)args.size(), argv.data());
    } catch (const std::exception &ex) {
        if (errorMessage) *errorMessage = [NSString stringWithUTF8String:ex.what()];
        [fm removeItemAtPath:staging error:nil];
        return NO;
    } catch (...) {
        if (errorMessage) *errorMessage = @"Unknown error while extracting the installer.";
        [fm removeItemAtPath:staging error:nil];
        return NO;
    }

    [fm removeItemAtPath:staging error:nil];

    if (rc != 0) {
        if (errorMessage) *errorMessage =
            [NSString stringWithFormat:@"The installer extractor exited with code %d.", rc];
        return NO;
    }

    // Sanity: did we get the archive wartool needs?
    if (![fm fileExistsAtPath:[outDir stringByAppendingPathComponent:@"Install.mpq"]]) {
        if (errorMessage) *errorMessage =
            @"Extraction finished but Install.mpq was not produced. Is this a Warcraft II GOG installer?";
        return NO;
    }
    return YES;
}

@end
