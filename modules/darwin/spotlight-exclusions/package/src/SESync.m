#import "SESync.h"

#import "SEError.h"

static NSArray<NSString *> *SESorted(NSSet<NSString *> *paths) {
  return [paths.allObjects sortedArrayUsingSelector:@selector(compare:)];
}

static NSString *SEDescription(NSSet<NSString *> *paths) {
  return paths.count == 0 ? @"nothing" : [SESorted(paths) componentsJoinedByString:@", "];
}

BOOL SESynchronize(id<SEExclusionStore> store, NSArray<NSString *> *declared,
                   SEOtherEntries otherEntries, void (^report)(NSString *line), NSError **error) {
  NSArray<NSString *> *current = [store exclusionsWithError:error];
  if (current == nil) {
    return NO;
  }
  NSSet<NSString *> *declaredPaths = [NSSet setWithArray:declared];
  NSSet<NSString *> *currentPaths = [NSSet setWithArray:current];

  NSMutableSet<NSString *> *toAdd = [declaredPaths mutableCopy];
  [toAdd minusSet:currentPaths];
  NSMutableSet<NSString *> *toRemove = [NSMutableSet set];
  if (otherEntries == SEOtherEntriesRemove) {
    [toRemove unionSet:currentPaths];
    [toRemove minusSet:declaredPaths];
  }
  if (toAdd.count == 0 && toRemove.count == 0) {
    return YES;
  }

  for (NSString *path in SESorted(toAdd)) {
    if (![store setExcluded:YES path:path error:error]) {
      return NO;
    }
    report([@"excluded: " stringByAppendingString:path]);
  }
  for (NSString *path in SESorted(toRemove)) {
    if (![store setExcluded:NO path:path error:error]) {
      return NO;
    }
    report([@"no longer excluded: " stringByAppendingString:path]);
  }

  NSArray<NSString *> *result = [store exclusionsWithError:error];
  if (result == nil) {
    return NO;
  }
  NSSet<NSString *> *resultPaths = [NSSet setWithArray:result];
  BOOL keepsOthers = otherEntries == SEOtherEntriesKeep;
  BOOL matches = keepsOthers ? [declaredPaths isSubsetOfSet:resultPaths]
                             : [resultPaths isEqualToSet:declaredPaths];
  if (!matches) {
    SESetError(error, SEErrorVerificationFailed,
               @"the Search Privacy list does not match after the changes: expected %@%@, found %@",
               keepsOthers ? @"at least " : @"", SEDescription(declaredPaths),
               SEDescription(resultPaths));
    return NO;
  }
  return YES;
}
