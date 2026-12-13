#pragma once
#import <UIKit/UIKit.h>

@interface KS999HomeChannelSettingsController : UITableViewController
@end

// Push only; the owner supplies the original pre-plugin navigation snapshot.
FOUNDATION_EXPORT BOOL ks999_openHomeChannelSettings(UIViewController *owner,
    UIColor *background, BOOL previousNavigationHidden);
