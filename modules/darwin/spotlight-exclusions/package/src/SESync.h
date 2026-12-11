#import <Foundation/Foundation.h>

#import "SEExclusionStore.h"

NS_ASSUME_NONNULL_BEGIN

/// What happens to the entries of the list other than the declared ones.
typedef NS_ENUM(NSInteger, SEOtherEntries) {
  /// They are removed, so the list ends up exactly the declared one.
  SEOtherEntriesRemove,
  /// They are left alone, so the list ends up containing at least the declared paths.
  SEOtherEntriesKeep,
};

/// Brings the list in `store` in line with `declared`.
///
/// Adds the declared paths that are missing, removes the other entries if `otherEntries` says so,
/// and then reads the list back, because the store accepting a call does not prove that the list
/// changed. Nothing is written if the list already matches. `report` receives one line per change.
///
/// Returns NO with `error` set on the first failure. Changes made before it are not rolled back:
/// the next run converges from whatever state is left. Additions come before removals, so a run
/// that fails halfway leaves too much excluded rather than too little.
BOOL SESynchronize(id<SEExclusionStore> store, NSArray<NSString *> *declared,
                   SEOtherEntries otherEntries, void (^report)(NSString *line), NSError **error);

NS_ASSUME_NONNULL_END
