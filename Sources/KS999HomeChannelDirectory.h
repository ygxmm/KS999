#import <Foundation/Foundation.h>
#import "KS999HomeChannelPreferences.h"

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT NSNotificationName const KS999HomeChannelCatalogDidChangeNotification;
FOUNDATION_EXPORT NSString *const KS999HomeChannelCatalogStorageKey;

/// YES only after this process accepted a complete directory from the live native home page.
FOUNDATION_EXPORT BOOL ks999_homeChannelCatalogIsConfirmed(void);

/// Accepts only a complete, validated native home directory. Empty and partial snapshots are ignored.
FOUNDATION_EXPORT void ks999_acceptHomeChannelCatalog(NSArray<NSDictionary<NSString *, id> *> *catalog);

/// Retain the display snapshot but refuse preference writes until it is confirmed again.
FOUNDATION_EXPORT void ks999_invalidateHomeChannelCatalog(void);

/// Read only the bound root and its home configuration. Never construct a controller.
FOUNDATION_EXPORT NSArray<NSDictionary<NSString *, id> *> *ks999_readLiveHomeChannelCatalog(void);

NS_ASSUME_NONNULL_END
