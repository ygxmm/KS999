#pragma once
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT id ks999_sidebarData(id original);
FOUNDATION_EXPORT BOOL ks999_isSidebarItem(id item);
FOUNDATION_EXPORT void ks999_captureSidebarNavigation(UIViewController *owner, id item);
FOUNDATION_EXPORT void ks999_openSidebarSettings(id item);
