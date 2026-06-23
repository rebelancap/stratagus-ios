//
//  AppDelegate.m
//  Stratagus (iOS)
//
//  Minimal app delegate. Under the iOS 27 scene lifecycle, UIKit drives the
//  app through SceneDelegate; the SDL_APP_* lifecycle events are pushed from
//  there. We keep the background/foreground hooks here too as a harmless
//  fallback for any non-scene launch path.
//

#import "AppDelegate.h"
#import <SDL2/SDL.h>

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    return YES;
}

- (void)applicationWillResignActive:(UIApplication *)application {
    SDL_Event e; e.type = SDL_APP_WILLENTERBACKGROUND; SDL_PushEvent(&e);
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
    SDL_Event e; e.type = SDL_APP_DIDENTERFOREGROUND; SDL_PushEvent(&e);
}

@end
