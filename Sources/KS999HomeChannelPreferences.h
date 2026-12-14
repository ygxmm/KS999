#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// FOUNDATION_EXPORT supplies C linkage to Objective-C++ callers as well.
FOUNDATION_EXPORT NSString *const KS999HiddenHomeChannelIDsKey;
FOUNDATION_EXPORT NSString *const KS999HomeChannelSortHiddenKey;
FOUNDATION_EXPORT NSNotificationName const KS999HomeChannelPreferencesDidChangeNotification;

// Main only; immutable value copies, no retained native owner. Empty means unavailable.
FOUNDATION_EXPORT NSArray<NSDictionary<NSString *, id> *> *ks999_homeChannelCatalog(void);
// Thread-safe reads. Missing keys read as empty/NO without writing defaults.
FOUNDATION_EXPORT NSSet<NSString *> *ks999_hiddenHomeChannelIDs(void);
FOUNDATION_EXPORT BOOL ks999_isHomeChannelHidden(NSString *identifier);
// Main only. NO means invalid/stale/unavailable/last-visible; failure never writes.
FOUNDATION_EXPORT BOOL ks999_setHomeChannelHidden(NSString *identifier, BOOL hidden);
FOUNDATION_EXPORT BOOL ks999_isHomeChannelSortHidden(void);
FOUNDATION_EXPORT void ks999_setHomeChannelSortHidden(BOOL hidden);

NS_ASSUME_NONNULL_END
