#pragma once
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSUInteger, KS999AboutSection) {
    KS999AboutSectionPlugin,
    KS999AboutSectionLicense,
};

typedef BOOL (^KS999AboutActivation)(KS999AboutSection section);

FOUNDATION_EXPORT UIStackView *ks999_makeAboutGroup(KS999AboutActivation activate);

@interface KS999AboutController : UIViewController
@property (nonatomic, strong) UIColor *nativeBackground;
@property (nonatomic, weak) UIViewController *navigationOwner;
@property (nonatomic, weak) UINavigationController *managedNavigation;
@property (nonatomic) BOOL previousNavigationHidden;
- (instancetype)initWithSection:(KS999AboutSection)section;
@end
