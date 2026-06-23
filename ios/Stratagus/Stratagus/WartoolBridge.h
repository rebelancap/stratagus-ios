//
//  WartoolBridge.h
//  Stratagus (iOS)
//
//  Objective-C facade over Wargus's wartool (compiled into libwartool.a). Runs
//  the data extraction in-process: copies the bundled Wargus assets into the
//  target data.Wargus folder, then invokes wartoolMain() on the user-selected
//  Warcraft II data folder (which must contain Install.mpq + Support/).
//

#import <Foundation/Foundation.h>

@interface WartoolBridge : NSObject

/// Runs the full extraction synchronously (call off the main thread).
///   sourceDir - folder containing Install.mpq + Support/ (Battle.net/GoG).
///   dataDir   - destination, normally Documents/data.Wargus.
/// Returns YES on success. On failure returns NO and sets *errorMessage.
+ (BOOL)extractFromSourceDir:(NSString *)sourceDir
                   toDataDir:(NSString *)dataDir
                errorMessage:(NSString **)errorMessage;

@end
