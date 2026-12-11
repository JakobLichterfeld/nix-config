#import <Foundation/Foundation.h>

#import "SEExclusionStore.h"

NS_ASSUME_NONNULL_BEGIN

/// The live Search Privacy list, the one System Settings > Spotlight > Search Privacy shows.
///
/// macOS has no public interface for it. This calls the private CoreServices functions
/// `_MDCopyExclusionList` and `_MDSetExclusion`, looked up at run time so that a macOS version
/// without them yields `SEErrorUnavailable` instead of a binary that fails to load.
@interface SECoreServicesStore : NSObject <SEExclusionStore>

- (instancetype)init NS_UNAVAILABLE;

/// The store, or nil with `SEErrorUnavailable` if CoreServices does not provide the functions.
+ (nullable instancetype)storeWithError:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
