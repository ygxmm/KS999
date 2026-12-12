#pragma once
#ifdef __OBJC__
#import <Foundation/Foundation.h>
FOUNDATION_EXPORT BOOL ks999_installAdFloatHooks(void);
FOUNDATION_EXPORT void ks999_refreshAdFloat(void);
#else
#include <stdbool.h>
extern bool ks999_installAdFloatHooks(void);
extern void ks999_refreshAdFloat(void);
#endif
