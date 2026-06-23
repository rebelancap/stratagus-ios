//
//  main.m
//  Stratagus (iOS)
//
//  Standard UIKit entry point. We provide our own main() (the engine's
//  main.cpp is NOT compiled into libstratagus_lib.a), so SDL's main shim is
//  bypassed entirely; GameViewController later calls SDL_SetMainReady() before
//  invoking stratagusMain().
//

#import <UIKit/UIKit.h>
#import "AppDelegate.h"

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}
