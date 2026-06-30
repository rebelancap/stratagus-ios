//
//  GameViewController.m
//  Stratagus (iOS)
//
//  On first appearance: set SDL hints, point the working directory at Documents,
//  and call the engine entry point stratagusMain(). The engine creates its own
//  SDL window (grafted onto the scene via iOS_GraftSDLWindow), so this view is
//  just a black backdrop.
//
//  stratagusMain() is a blocking call that runs the engine's main loop; it does
//  not return until the engine exits.
//

#import "GameViewController.h"
#import "StratagusDataHelper.h"
#import "DataImportViewController.h"
#import "WartoolBridge.h"
#import <SDL2/SDL.h>
#include <unistd.h>   // dup2(), for the on-device engine log redirect

// Engine entry point. Declared in engine/src/include/stratagus.h, defined in
// stratagus.cpp (inside libstratagus_lib.a). main.cpp (which calls it) is NOT
// in the static lib, so we call stratagusMain() directly.
extern int stratagusMain(int argc, char **argv);

@implementation GameViewController {
    BOOL _started;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _started = NO;
    self.view.backgroundColor = UIColor.blackColor;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_started) return;
    _started = YES;
    [self startStratagus];
}

- (void)startStratagus {
    NSString *docs = [StratagusDataHelper documentsDirectory];
    NSLog(@"[STRATAGUS] Documents: %@", docs);
    NSLog(@"[STRATAGUS] Documents contents: %@",
          [[NSFileManager defaultManager] contentsOfDirectoryAtPath:docs error:nil]);

    if (![StratagusDataHelper hasGameData]) {
        [self presentImportUI];
        return;
    }

    // Game data already imported. Re-sync the bundled Lua/scripts so script-only
    // changes shipped in a new app build (e.g. the iPhone resolution menu) take
    // effect on this launch without a full GoG re-extract.
    [WartoolBridge refreshBundledScriptsInDataDir:[StratagusDataHelper engineDataDirectory]];

    [self runEngine];
}

// Show the on-device data importer; when it finishes, launch the engine.
- (void)presentImportUI {
    DataImportViewController *vc = [[DataImportViewController alloc] init];
    __weak GameViewController *weakSelf = self;
    vc.onImportComplete = ^{
        GameViewController *strongSelf = weakSelf;
        [strongSelf dismissViewControllerAnimated:YES completion:^{
            [strongSelf runEngine];
        }];
    };
    vc.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:vc animated:NO completion:nil];
}

- (void)runEngine {
    // Mirror all engine stdout/stderr to Documents/stratagus_log.txt. iOS has no
    // console, and simctl's capture is unreliable for long sessions, so route the
    // engine's diagnostics (ErrorPrint/DebugPrint, the single-player sync check, and
    // data-driven fatals like unknown unit types) to a file we can read back.
    // Truncated each launch.
    NSString *logFile = [[StratagusDataHelper documentsDirectory]
                         stringByAppendingPathComponent:@"stratagus_log.txt"];
    if (freopen(logFile.fileSystemRepresentation, "w", stdout) != NULL) {
        dup2(fileno(stdout), fileno(stderr));   // stderr -> same file (shared offset)
    }

    // Unbuffered so output isn't lost if the engine exits abruptly.
    setvbuf(stdout, NULL, _IONBF, 0);
    setvbuf(stderr, NULL, _IONBF, 0);

    // SDL hints for iOS: we manage main ourselves, keep landscape, hide the
    // home indicator.
    SDL_SetMainReady();
    SDL_SetHint(SDL_HINT_IOS_HIDE_HOME_INDICATOR, "2");
    SDL_SetHint(SDL_HINT_ORIENTATIONS, "LandscapeLeft LandscapeRight");

    // Run the engine from the data directory (data.Wargus if present) so it
    // finds scripts/stratagus.lua, graphics/, ... relative to the cwd.
    NSString *dataDir = [StratagusDataHelper engineDataDirectory];
    [[NSFileManager defaultManager] changeCurrentDirectoryPath:dataDir];
    NSLog(@"[STRATAGUS] launching engine from: %@", dataDir);

    char *argv[] = { (char *)"stratagus", NULL };
    int argc = 1;

    NSLog(@"[STRATAGUS] calling stratagusMain()...");
    int rc = stratagusMain(argc, argv);
    NSLog(@"[STRATAGUS] stratagusMain() returned %d", rc);
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskLandscape;
}

@end
