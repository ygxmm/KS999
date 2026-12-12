#pragma once
#import <UIKit/UIKit.h>

@interface KS999PublishTimeSettingsController : UIViewController
@end

// The owner supplies the pre-plugin snapshot, as it does for the About page.
FOUNDATION_EXPORT BOOL ks999_openPublishTimeSettings(UIViewController *owner,
    UIColor *background, BOOL previousNavigationHidden);
