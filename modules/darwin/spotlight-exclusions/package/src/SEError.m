#import "SEError.h"

NSErrorDomain const SEErrorDomain = @"spotlight-exclude";

void SESetError(NSError **error, SEErrorCode code, NSString *format, ...) {
  if (error == NULL) {
    return;
  }
  va_list arguments;
  va_start(arguments, format);
  NSString *message = [[NSString alloc] initWithFormat:format arguments:arguments];
  va_end(arguments);
  *error = [NSError errorWithDomain:SEErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey : message}];
}
