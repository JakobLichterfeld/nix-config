#import "SECoreServicesStore.h"

#include <dlfcn.h>

#import "SEError.h"

static const char *const kFrameworkPath =
    "/System/Library/Frameworks/CoreServices.framework/CoreServices";

// Returns a retained CFArray of CFString, or NULL.
typedef CFTypeRef _Nullable (*SECopyExclusionListFunction)(void);
// Returns 0 if the call was accepted. A path that does not exist is rejected (-71 on macOS 27).
typedef int (*SESetExclusionFunction)(CFStringRef path, Boolean excluded);

@implementation SECoreServicesStore {
  SECopyExclusionListFunction _copyExclusionList;
  SESetExclusionFunction _setExclusion;
}

+ (nullable instancetype)storeWithError:(NSError **)error {
  // The handle stays open for the life of the process.
  void *framework = dlopen(kFrameworkPath, RTLD_NOW);
  if (framework == NULL) {
    SESetError(error, SEErrorUnavailable, @"cannot load %s: %s", kFrameworkPath, dlerror());
    return nil;
  }
  void *copyExclusionList = dlsym(framework, "_MDCopyExclusionList");
  void *setExclusion = dlsym(framework, "_MDSetExclusion");
  if (copyExclusionList == NULL || setExclusion == NULL) {
    SESetError(error, SEErrorUnavailable,
               @"this macOS version does not provide %s in CoreServices",
               copyExclusionList == NULL ? "_MDCopyExclusionList" : "_MDSetExclusion");
    return nil;
  }

  return [[self alloc] initWithCopyExclusionList:(SECopyExclusionListFunction)copyExclusionList
                                    setExclusion:(SESetExclusionFunction)setExclusion];
}

- (instancetype)initWithCopyExclusionList:(SECopyExclusionListFunction)copyExclusionList
                             setExclusion:(SESetExclusionFunction)setExclusion {
  self = [super init];
  if (self != nil) {
    _copyExclusionList = copyExclusionList;
    _setExclusion = setExclusion;
  }
  return self;
}

- (nullable NSArray<NSString *> *)exclusionsWithError:(NSError **)error {
  id list = CFBridgingRelease(_copyExclusionList());
  if (![list isKindOfClass:[NSArray class]]) {
    SESetError(error, SEErrorReadFailed, @"_MDCopyExclusionList did not return a list");
    return nil;
  }
  for (id entry in (NSArray *)list) {
    if (![entry isKindOfClass:[NSString class]]) {
      SESetError(error, SEErrorReadFailed,
                 @"_MDCopyExclusionList returned an entry that is not a path");
      return nil;
    }
  }
  return list;
}

- (BOOL)setExcluded:(BOOL)excluded path:(NSString *)path error:(NSError **)error {
  int status = _setExclusion((__bridge CFStringRef)path, excluded ? 1 : 0);
  if (status != 0) {
    SESetError(error, SEErrorWriteFailed, @"cannot %@ %@: _MDSetExclusion returned %d",
               excluded ? @"exclude" : @"stop excluding", path, status);
    return NO;
  }
  return YES;
}

@end
