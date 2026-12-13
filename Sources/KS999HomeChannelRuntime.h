#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
// Install only the two frozen native array/update hooks. Main-thread only.
FOUNDATION_EXPORT BOOL ks999_installHomeChannelHooks(void);
FOUNDATION_EXPORT void ks999_refreshHomeChannels(void);
FOUNDATION_EXPORT void ks999_requestHomeChannelCatalog(void);
FOUNDATION_EXPORT void ks999_refreshHomeChannelsForController(UIViewController *controller);
// nil: no managed state; @[]: managed but no longer entitled. Never mutates.
FOUNDATION_EXPORT NSArray<NSDictionary<NSString *, id> *> * _Nullable
ks999_homeChannelRuntimeCatalog(UIViewController *box, id config);
NS_ASSUME_NONNULL_END
