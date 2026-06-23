//
//  GameViewController.h
//  Stratagus (iOS)
//
//  Plain UIViewController (no Metal/MetalKit dependency). SDL owns rendering;
//  this controller just provides a root view, sets iOS/SDL hints, and launches
//  the engine on first appearance.
//

#import <UIKit/UIKit.h>

@interface GameViewController : UIViewController
@end
