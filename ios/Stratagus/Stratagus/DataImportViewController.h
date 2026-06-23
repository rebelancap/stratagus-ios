//
//  DataImportViewController.h
//  Stratagus (iOS)
//
//  Shown when no playable data is present. Lets the user pick their Warcraft II
//  data folder (Install.mpq + Support/) with the Files app and extracts it
//  on-device into Documents/data.Wargus via WartoolBridge. Calls completion
//  when the data is ready so the host can launch the engine.
//

#import <UIKit/UIKit.h>

@interface DataImportViewController : UIViewController

/// Called on the main thread once data.Wargus has been successfully produced.
@property (nonatomic, copy) void (^onImportComplete)(void);

@end
