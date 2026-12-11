#import "SEPaths.h"

#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#import "SEError.h"

NSString *SECanonicalDirectory(NSString *path, NSError **error) {
  if (![path hasPrefix:@"/"]) {
    SESetError(error, SEErrorInvalidPath, @"%@ is not an absolute path", path);
    return nil;
  }

  char *resolved = realpath(path.fileSystemRepresentation, NULL);
  if (resolved == NULL) {
    int code = errno;
    if (code == ENOENT) {
      SESetError(error, SEErrorMissingDirectory, @"%@ does not exist", path);
    } else {
      SESetError(error, SEErrorInvalidPath, @"cannot resolve %@: %s", path, strerror(code));
    }
    return nil;
  }
  NSString *canonical =
      [[NSFileManager defaultManager] stringWithFileSystemRepresentation:resolved
                                                                  length:strlen(resolved)];
  free(resolved);

  struct stat info;
  if (stat(canonical.fileSystemRepresentation, &info) != 0) {
    int code = errno;
    SESetError(error, SEErrorInvalidPath, @"cannot inspect %@: %s", canonical, strerror(code));
    return nil;
  }
  if (!S_ISDIR(info.st_mode)) {
    SESetError(error, SEErrorInvalidPath, @"%@ is not a directory", path);
    return nil;
  }
  return canonical;
}
