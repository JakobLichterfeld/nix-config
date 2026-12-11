#import <Foundation/Foundation.h>

#include <stdio.h>
#include <stdlib.h>
#include <sysexits.h>

#import "SECoreServicesStore.h"
#import "SEError.h"
#import "SEPaths.h"
#import "SESync.h"

static void SEPrintLine(FILE *stream, NSString *line) {
  fprintf(stream, "%s\n", line.UTF8String);
}

static int SEFail(NSError *error) {
  SEPrintLine(stderr, [@"spotlight-exclude: error: "
                          stringByAppendingString:error.localizedDescription]);
  return error.code == SEErrorUnavailable ? EX_UNAVAILABLE : EXIT_FAILURE;
}

static int SEUsage(void) {
  fputs("usage: spotlight-exclude list\n"
        "       spotlight-exclude sync [<directory>...]\n"
        "       spotlight-exclude add [<directory>...]\n"
        "\n"
        "list  prints the Spotlight Search Privacy list, one path per line.\n"
        "sync  makes the list exactly the given directories: adds the missing ones and\n"
        "      removes every other entry. Without directories it empties the list.\n"
        "add   adds the missing ones of the given directories and removes nothing.\n"
        "\n"
        "A directory is given as an absolute path. One that does not exist is skipped and\n"
        "reported, because the list cannot hold it.\n",
        stderr);
  return EX_USAGE;
}

static int SEList(void) {
  NSError *error = nil;
  SECoreServicesStore *store = [SECoreServicesStore storeWithError:&error];
  if (store == nil) {
    return SEFail(error);
  }
  NSArray<NSString *> *exclusions = [store exclusionsWithError:&error];
  if (exclusions == nil) {
    return SEFail(error);
  }
  for (NSString *path in [exclusions sortedArrayUsingSelector:@selector(compare:)]) {
    SEPrintLine(stdout, path);
  }
  return EXIT_SUCCESS;
}

static int SESynchronizeDirectories(NSArray<NSString *> *directories,
                                    SEOtherEntries otherEntries) {
  NSError *error = nil;

  // Every path is checked before the list is touched, so an invalid one changes nothing.
  NSMutableArray<NSString *> *declared = [NSMutableArray array];
  for (NSString *directory in directories) {
    NSString *canonical = SECanonicalDirectory(directory, &error);
    if (canonical != nil) {
      [declared addObject:canonical];
    } else if (error.code == SEErrorMissingDirectory) {
      // The list cannot hold a path that does not exist; the next run picks it up.
      SEPrintLine(stdout, [@"skipped, does not exist: " stringByAppendingString:directory]);
    } else {
      return SEFail(error);
    }
  }

  SECoreServicesStore *store = [SECoreServicesStore storeWithError:&error];
  if (store == nil) {
    return SEFail(error);
  }
  BOOL synchronized = SESynchronize(
      store, declared, otherEntries,
      ^(NSString *line) {
        SEPrintLine(stdout, line);
      },
      &error);
  return synchronized ? EXIT_SUCCESS : SEFail(error);
}

int main(void) {
  @autoreleasepool {
    NSArray<NSString *> *arguments = NSProcessInfo.processInfo.arguments;
    NSString *command = arguments.count > 1 ? arguments[1] : nil;
    NSArray<NSString *> *operands =
        arguments.count > 2 ? [arguments subarrayWithRange:NSMakeRange(2, arguments.count - 2)]
                            : @[];

    if ([command isEqualToString:@"list"] && operands.count == 0) {
      return SEList();
    }
    if ([command isEqualToString:@"sync"]) {
      return SESynchronizeDirectories(operands, SEOtherEntriesRemove);
    }
    if ([command isEqualToString:@"add"]) {
      return SESynchronizeDirectories(operands, SEOtherEntriesKeep);
    }
    return SEUsage();
  }
}
