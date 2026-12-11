// Unit tests for the synchronization and the path handling.
// They run against an in-memory list and temporary directories, never the live Search Privacy list.
#import <Foundation/Foundation.h>

#include <stdio.h>
#include <stdlib.h>

#import "SEError.h"
#import "SEExclusionStore.h"
#import "SEPaths.h"
#import "SESync.h"

static int failures = 0;

// Variadic, because the commas of an array literal would otherwise split the condition.
#define EXPECT(...)                                                                          \
  do {                                                                                       \
    if (!(__VA_ARGS__)) {                                                                    \
      failures++;                                                                            \
      fprintf(stderr, "%s:%d: expectation failed: %s\n", __FILE__, __LINE__, #__VA_ARGS__);  \
    }                                                                                        \
  } while (0)

#pragma mark - In-memory store

@interface FakeStore : NSObject <SEExclusionStore>
@property(nonatomic) NSMutableArray<NSString *> *entries;
/// Every write in call order, as "+<path>" or "-<path>".
@property(nonatomic) NSMutableArray<NSString *> *writes;
@property(nonatomic) BOOL failsToRead;
@property(nonatomic, nullable) NSString *rejectedPath;
/// Accepts writes without changing the list, like the live store does for some calls.
@property(nonatomic) BOOL ignoresWrites;
@end

@implementation FakeStore

+ (instancetype)storeWithEntries:(NSArray<NSString *> *)entries {
  FakeStore *store = [[FakeStore alloc] init];
  store.entries = [entries mutableCopy];
  store.writes = [NSMutableArray array];
  return store;
}

- (nullable NSArray<NSString *> *)exclusionsWithError:(NSError **)error {
  if (self.failsToRead) {
    SESetError(error, SEErrorReadFailed, @"read failed");
    return nil;
  }
  return [self.entries copy];
}

- (BOOL)setExcluded:(BOOL)excluded path:(NSString *)path error:(NSError **)error {
  if ([path isEqualToString:self.rejectedPath]) {
    SESetError(error, SEErrorWriteFailed, @"write failed");
    return NO;
  }
  [self.writes addObject:[(excluded ? @"+" : @"-") stringByAppendingString:path]];
  if (!self.ignoresWrites) {
    [self.entries removeObject:path];
    if (excluded) {
      [self.entries addObject:path];
    }
  }
  return YES;
}

@end

#pragma mark - Synchronization

static BOOL SynchronizeWith(SEOtherEntries otherEntries, FakeStore *store,
                            NSArray<NSString *> *declared, NSMutableArray<NSString *> *report,
                            NSError **error) {
  return SESynchronize(
      store, declared, otherEntries,
      ^(NSString *line) {
        [report addObject:line];
      },
      error);
}

static BOOL Synchronize(FakeStore *store, NSArray<NSString *> *declared,
                        NSMutableArray<NSString *> *report, NSError **error) {
  return SynchronizeWith(SEOtherEntriesRemove, store, declared, report, error);
}

static BOOL SynchronizeKeepingOthers(FakeStore *store, NSArray<NSString *> *declared,
                                         NSMutableArray<NSString *> *report, NSError **error) {
  return SynchronizeWith(SEOtherEntriesKeep, store, declared, report, error);
}

static void TestAddsMissingAndRemovesUndeclared(void) {
  FakeStore *store = [FakeStore storeWithEntries:@[ @"/keep", @"/stale" ]];
  NSMutableArray<NSString *> *report = [NSMutableArray array];
  NSError *error = nil;

  EXPECT(Synchronize(store, @[ @"/keep", @"/new" ], report, &error));
  EXPECT(error == nil);
  EXPECT([[NSSet setWithArray:store.entries] isEqualToSet:[NSSet setWithArray:@[ @"/keep", @"/new" ]]]);
  // Additions come first, so a run that fails halfway never leaves too little excluded.
  EXPECT([store.writes isEqualToArray:(@[ @"+/new", @"-/stale" ])]);
  EXPECT([report isEqualToArray:(@[ @"excluded: /new", @"no longer excluded: /stale" ])]);
}

static void TestWritesNothingWhenTheListMatches(void) {
  FakeStore *store = [FakeStore storeWithEntries:@[ @"/b", @"/a" ]];
  NSMutableArray<NSString *> *report = [NSMutableArray array];
  NSError *error = nil;

  EXPECT(Synchronize(store, @[ @"/a", @"/b", @"/a" ], report, &error));
  EXPECT(store.writes.count == 0);
  EXPECT(report.count == 0);
}

static void TestEmptiesTheListWhenNothingIsDeclared(void) {
  FakeStore *store = [FakeStore storeWithEntries:@[ @"/a" ]];
  NSMutableArray<NSString *> *report = [NSMutableArray array];
  NSError *error = nil;

  EXPECT(Synchronize(store, @[], report, &error));
  EXPECT(store.entries.count == 0);
}

static void TestReadFailureWritesNothing(void) {
  FakeStore *store = [FakeStore storeWithEntries:@[ @"/stale" ]];
  store.failsToRead = YES;
  NSMutableArray<NSString *> *report = [NSMutableArray array];
  NSError *error = nil;

  EXPECT(!Synchronize(store, @[ @"/new" ], report, &error));
  EXPECT(error.code == SEErrorReadFailed);
  EXPECT(store.writes.count == 0);
}

static void TestWriteFailureStopsAndIsReported(void) {
  FakeStore *store = [FakeStore storeWithEntries:@[ @"/stale" ]];
  store.rejectedPath = @"/b";
  NSMutableArray<NSString *> *report = [NSMutableArray array];
  NSError *error = nil;

  EXPECT(!Synchronize(store, @[ @"/a", @"/b", @"/c" ], report, &error));
  EXPECT(error.code == SEErrorWriteFailed);
  // Stops at the first failure: /c is not added and /stale is not removed.
  EXPECT([store.writes isEqualToArray:(@[ @"+/a" ])]);
  EXPECT([report isEqualToArray:(@[ @"excluded: /a" ])]);
}

static void TestAcceptedWriteWithoutEffectFailsVerification(void) {
  FakeStore *store = [FakeStore storeWithEntries:@[]];
  store.ignoresWrites = YES;
  NSMutableArray<NSString *> *report = [NSMutableArray array];
  NSError *error = nil;

  EXPECT(!Synchronize(store, @[ @"/new" ], report, &error));
  EXPECT(error.code == SEErrorVerificationFailed);
  EXPECT([error.localizedDescription containsString:@"expected /new, found nothing"]);
}

static void TestKeepingOthersAddsMissingAndRemovesNothing(void) {
  FakeStore *store = [FakeStore storeWithEntries:@[ @"/manual" ]];
  NSMutableArray<NSString *> *report = [NSMutableArray array];
  NSError *error = nil;

  EXPECT(SynchronizeKeepingOthers(store, @[ @"/new" ], report, &error));
  EXPECT(error == nil);
  EXPECT([[NSSet setWithArray:store.entries] isEqualToSet:[NSSet setWithArray:@[ @"/manual", @"/new" ]]]);
  EXPECT([store.writes isEqualToArray:(@[ @"+/new" ])]);
  EXPECT([report isEqualToArray:(@[ @"excluded: /new" ])]);
}

static void TestKeepingOthersWritesNothingWhenTheDeclaredAreListed(void) {
  FakeStore *store = [FakeStore storeWithEntries:@[ @"/manual", @"/a" ]];
  NSMutableArray<NSString *> *report = [NSMutableArray array];
  NSError *error = nil;

  EXPECT(SynchronizeKeepingOthers(store, @[ @"/a" ], report, &error));
  EXPECT(store.writes.count == 0);
  EXPECT(report.count == 0);

  // Declaring nothing leaves the list alone instead of emptying it.
  EXPECT(SynchronizeKeepingOthers(store, @[], report, &error));
  EXPECT(store.writes.count == 0);
  EXPECT(store.entries.count == 2);
}

static void TestKeepingOthersStillVerifiesTheAdditions(void) {
  FakeStore *store = [FakeStore storeWithEntries:@[ @"/manual" ]];
  store.ignoresWrites = YES;
  NSMutableArray<NSString *> *report = [NSMutableArray array];
  NSError *error = nil;

  EXPECT(!SynchronizeKeepingOthers(store, @[ @"/new" ], report, &error));
  EXPECT(error.code == SEErrorVerificationFailed);
  EXPECT([error.localizedDescription containsString:@"expected at least /new, found /manual"]);
}

#pragma mark - Paths

static NSString *MakeTemporaryDirectory(void) {
  NSString *path = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[@"spotlight-exclude-tests-"
                                         stringByAppendingString:NSUUID.UUID.UUIDString]];
  NSError *error = nil;
  if (![[NSFileManager defaultManager] createDirectoryAtPath:path
                                 withIntermediateDirectories:YES
                                                  attributes:nil
                                                       error:&error]) {
    fprintf(stderr, "cannot create %s: %s\n", path.UTF8String,
            error.localizedDescription.UTF8String);
    exit(EXIT_FAILURE);
  }
  return path;
}

static void TestCanonicalDirectory(void) {
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = MakeTemporaryDirectory();
  NSString *directory = [root stringByAppendingPathComponent:@"directory"];
  NSString *file = [root stringByAppendingPathComponent:@"file"];
  NSString *link = [root stringByAppendingPathComponent:@"link"];
  EXPECT([files createDirectoryAtPath:directory
          withIntermediateDirectories:NO
                           attributes:nil
                                error:NULL]);
  EXPECT([files createFileAtPath:file contents:[NSData data] attributes:nil]);
  EXPECT([files createSymbolicLinkAtPath:link withDestinationPath:directory error:NULL]);

  NSError *error = nil;
  NSString *canonical = SECanonicalDirectory(directory, &error);
  EXPECT(canonical != nil);
  EXPECT([canonical hasPrefix:@"/"]);
  EXPECT([canonical.lastPathComponent isEqualToString:@"directory"]);

  // A symbolic link resolves to the directory it points to, and so does a path through "..".
  EXPECT([SECanonicalDirectory(link, &error) isEqualToString:canonical]);
  NSString *detour = [root stringByAppendingPathComponent:@"directory/../directory"];
  EXPECT([SECanonicalDirectory(detour, &error) isEqualToString:canonical]);

  error = nil;
  EXPECT(SECanonicalDirectory([root stringByAppendingPathComponent:@"missing"], &error) == nil);
  EXPECT(error.code == SEErrorMissingDirectory);

  error = nil;
  EXPECT(SECanonicalDirectory(file, &error) == nil);
  EXPECT(error.code == SEErrorInvalidPath);

  error = nil;
  EXPECT(SECanonicalDirectory(@"relative/path", &error) == nil);
  EXPECT(error.code == SEErrorInvalidPath);

  EXPECT([files removeItemAtPath:root error:NULL]);
}

int main(void) {
  @autoreleasepool {
    TestAddsMissingAndRemovesUndeclared();
    TestWritesNothingWhenTheListMatches();
    TestEmptiesTheListWhenNothingIsDeclared();
    TestReadFailureWritesNothing();
    TestWriteFailureStopsAndIsReported();
    TestAcceptedWriteWithoutEffectFailsVerification();
    TestKeepingOthersAddsMissingAndRemovesNothing();
    TestKeepingOthersWritesNothingWhenTheDeclaredAreListed();
    TestKeepingOthersStillVerifiesTheAdditions();
    TestCanonicalDirectory();
  }
  if (failures > 0) {
    fprintf(stderr, "%d expectation(s) failed\n", failures);
    return EXIT_FAILURE;
  }
  puts("all tests passed");
  return EXIT_SUCCESS;
}
