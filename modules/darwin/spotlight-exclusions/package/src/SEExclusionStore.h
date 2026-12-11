#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// The Spotlight Search Privacy list: the absolute paths of the directories Spotlight does not index.
///
/// The synchronization only talks to this protocol, so the tests can run it against an in-memory
/// list instead of the live one.
@protocol SEExclusionStore <NSObject>

/// The current entries, or nil with `error` set if the list cannot be read.
- (nullable NSArray<NSString *> *)exclusionsWithError:(NSError **)error;

/// Adds (`excluded` YES) or removes (`excluded` NO) the entry for `path`.
/// YES only says the store accepted the call, not that the list changed: read it back to be sure.
- (BOOL)setExcluded:(BOOL)excluded path:(NSString *)path error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
