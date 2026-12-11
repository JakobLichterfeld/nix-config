#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// The form of `path` that Spotlight stores: absolute, with every symbolic link resolved.
///
/// Returns nil with `SEErrorMissingDirectory` if `path` does not exist, which callers may treat as
/// "nothing to exclude yet" because the Search Privacy list rejects such paths, and with
/// `SEErrorInvalidPath` if it is not absolute, not a directory, or cannot be resolved.
NSString *_Nullable SECanonicalDirectory(NSString *path, NSError **error);

NS_ASSUME_NONNULL_END
