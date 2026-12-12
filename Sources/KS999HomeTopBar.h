#pragma once
#import <UIKit/UIKit.h>

// Optional module: returns NO without installing any hooks when the whole ABI group is unavailable.
BOOL ks999_installHomeTopBarHooks(void);
void ks999_refreshHomeTopBars(void);
void ks999_refreshHomeTopBarForController(UIViewController *controller);
