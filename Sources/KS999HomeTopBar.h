#pragma once
#import <UIKit/UIKit.h>

// Optional module: returns NO without installing any hooks when the whole ABI group is unavailable.
FOUNDATION_EXPORT BOOL ks999_installHomeTopBarHooks(void);
FOUNDATION_EXPORT void ks999_refreshHomeTopBars(void);
FOUNDATION_EXPORT void ks999_refreshHomeTopBarForController(UIViewController *controller);
