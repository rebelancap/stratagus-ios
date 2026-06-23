//
//  SceneDelegate.m
//  Stratagus (iOS)
//
//  Two jobs:
//
//  1. willConnectToSession creates GameViewController programmatically (no
//     storyboard), which kicks off the launch chain:
//       GameViewController.viewDidAppear -> startStratagus -> stratagusMain()
//     Inside stratagusMain, the engine eventually calls SDL_CreateWindow, which
//     under the iOS 27 SDK produces a UIWindow with no windowScene. iOS hides
//     such windows -> black screen.
//
//  2. iOS_GraftSDLWindow() is a C-linkage bridge the engine calls right after
//     SDL_CreateWindow (engine/src/video/sdl.cpp, [stratagus-ios patch]). It
//     attaches our active UIWindowScene to SDL's window and makes it key+visible,
//     lifting the iOS 27 visibility suppression.
//
//  Lifecycle events are routed to SDL via the scene* callbacks since UIKit no
//  longer delivers application* callbacks under scene-based apps.
//

#import "SceneDelegate.h"
#import "GameViewController.h"
#import <SDL2/SDL.h>
#import <SDL2/SDL_syswm.h>

@implementation SceneDelegate

- (void)scene:(UIScene *)scene
    willConnectToSession:(UISceneSession *)session
                 options:(UISceneConnectionOptions *)connectionOptions {
    UIWindowScene *windowScene = (UIWindowScene *)scene;

    GameViewController *gameVC = [[GameViewController alloc] init];
    self.window = [[UIWindow alloc] initWithWindowScene:windowScene];
    self.window.rootViewController = gameVC;
    [self.window makeKeyAndVisible];

    NSLog(@"[SCENE] launched: rootVC=%@", NSStringFromClass([gameVC class]));
}

// ---- SDL lifecycle routing (UIKit doesn't call AppDelegate.* under scenes) ----

- (void)sceneWillResignActive:(UIScene *)scene {
    SDL_Event e; e.type = SDL_APP_WILLENTERBACKGROUND; SDL_PushEvent(&e);
}
- (void)sceneDidEnterBackground:(UIScene *)scene {
    SDL_Event e; e.type = SDL_APP_DIDENTERBACKGROUND; SDL_PushEvent(&e);
}
- (void)sceneWillEnterForeground:(UIScene *)scene {
    SDL_Event e; e.type = SDL_APP_WILLENTERFOREGROUND; SDL_PushEvent(&e);
}
- (void)sceneDidBecomeActive:(UIScene *)scene {
    SDL_Event e; e.type = SDL_APP_DIDENTERFOREGROUND; SDL_PushEvent(&e);
}

@end

// ============================================================================
// C-linkage bridge for the engine.
//
// engine/src/video/sdl.cpp ([stratagus-ios patch]) calls this right after
// SDL_CreateWindow succeeds. We assign our active UIWindowScene to SDL's
// freshly created UIWindow and re-assert visibility, satisfying the iOS 27
// requirement that a UIWindow have a windowScene to be displayed.
// ============================================================================

void iOS_GraftSDLWindow(void *sdlWindowPtr) {
    if (!sdlWindowPtr) return;

    // The engine passes the SDL_Window* (TheWindow), NOT a UIWindow. Extract the
    // real UIKit window that SDL created via SDL_GetWindowWMInfo. (Casting the
    // SDL_Window struct straight to UIWindow and messaging it is a SIGSEGV.)
    SDL_Window *sdlWin = (SDL_Window *)sdlWindowPtr;
    SDL_SysWMinfo wmInfo;
    SDL_VERSION(&wmInfo.version);
    if (!SDL_GetWindowWMInfo(sdlWin, &wmInfo)) {
        NSLog(@"[SCENE] iOS_GraftSDLWindow: SDL_GetWindowWMInfo failed: %s", SDL_GetError());
        return;
    }
    if (wmInfo.subsystem != SDL_SYSWM_UIKIT) {
        NSLog(@"[SCENE] iOS_GraftSDLWindow: not a UIKit window (subsystem=%d)", wmInfo.subsystem);
        return;
    }
    UIWindow *sdlWindow = wmInfo.info.uikit.window;
    if (!sdlWindow) {
        NSLog(@"[SCENE] iOS_GraftSDLWindow: uikit.window is nil");
        return;
    }

    UIWindowScene *windowScene = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if ([s isKindOfClass:[UIWindowScene class]] &&
            s.activationState == UISceneActivationStateForegroundActive) {
            windowScene = (UIWindowScene *)s;
            break;
        }
    }
    if (!windowScene) {
        for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]]) {
                windowScene = (UIWindowScene *)s;
                break;
            }
        }
    }

    if (windowScene) {
        sdlWindow.windowScene = windowScene;
        [sdlWindow makeKeyAndVisible];
        NSLog(@"[SCENE] grafted SDL window to scene: %@", sdlWindow);
    } else {
        NSLog(@"[SCENE] iOS_GraftSDLWindow: no UIWindowScene available");
    }
}
