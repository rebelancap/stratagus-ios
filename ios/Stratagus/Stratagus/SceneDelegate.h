//
//  SceneDelegate.h
//  Stratagus (iOS)
//
//  iOS 27+ scene lifecycle adoption. Required for the app to launch at all
//  under the iOS 27 SDK. SDL2 still owns the actual game window; this delegate
//  just creates the root view controller and grafts SDL's window onto the
//  scene UIKit hands us (see iOS_GraftSDLWindow in SceneDelegate.m).
//

#import <UIKit/UIKit.h>

@interface SceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (strong, nonatomic) UIWindow *window;
@end
