#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSErrorDomain const SEErrorDomain;

typedef NS_ERROR_ENUM(SEErrorDomain, SEErrorCode) {
  /// The private CoreServices functions are missing on this macOS version.
  SEErrorUnavailable = 1,
  /// The Search Privacy list could not be read.
  SEErrorReadFailed,
  /// An entry could not be added or removed.
  SEErrorWriteFailed,
  /// The list read back after the changes is not the declared one.
  SEErrorVerificationFailed,
  /// A declared path is not absolute, not a directory, or cannot be resolved.
  SEErrorInvalidPath,
  /// A declared path does not exist.
  SEErrorMissingDirectory,
};

/// Stores a new error with the formatted message in `error`, if the caller asked for one.
void SESetError(NSError *_Nullable *_Nullable error, SEErrorCode code, NSString *format, ...)
    NS_FORMAT_FUNCTION(3, 4);

NS_ASSUME_NONNULL_END
