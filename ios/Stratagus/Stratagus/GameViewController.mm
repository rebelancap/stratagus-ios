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
        // TEMP TEST HOOK: if a staged folder Documents/_wc2_src (with Install.mpq)
        // is present, run extraction headlessly to validate the wartool->engine
        // path without driving the document picker. Remove before release.
        NSString *staged = [docs stringByAppendingPathComponent:@"_wc2_src"];
        NSString *stagedMpq = [staged stringByAppendingPathComponent:@"Install.mpq"];
        if ([[NSFileManager defaultManager] fileExistsAtPath:stagedMpq]) {
            [self runHeadlessExtractionFrom:staged];
            return;
        }
        [self presentImportUI];
        return;
    }

    [self runEngine];
}

// TEMP TEST HOOK (see startStratagus): headless extraction from a staged folder.
- (void)runHeadlessExtractionFrom:(NSString *)src {
    NSLog(@"[STRATAGUS][TEST] headless extraction from %@", src);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *dst = [StratagusDataHelper dataWargusDirectory];
        NSString *err = nil;
        NSDate *t0 = [NSDate date];
        BOOL ok = [WartoolBridge extractFromSourceDir:src toDataDir:dst errorMessage:&err];
        NSLog(@"[STRATAGUS][TEST] extraction ok=%d (%.0fs) err=%@",
              ok, -[t0 timeIntervalSinceNow], err);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) {
                [self runEngine];
            } else {
                NSLog(@"[STRATAGUS][TEST] EXTRACTION FAILED: %@", err);
            }
        });
    });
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
    // Unbuffered stdout so engine printf() output isn't lost if it exits abruptly.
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
