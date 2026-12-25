#pragma once
#import <UIKit/UIKit.h>

@interface KS999BottomTabSettingsController : UIViewController
@end

FOUNDATION_EXPORT BOOL ks999_openBottomTabSettings(UIViewController *owner,
                                                     UIColor *background,
                                                     BOOL previousNavigationHidden);
