#pragma once
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
FOUNDATION_EXPORT BOOL ks999_installCommercialPromotionHooks(void);
FOUNDATION_EXPORT void ks999_refreshCommercialPromotions(void);
#else
#include <stdbool.h>
extern bool ks999_installCommercialPromotionHooks(void);
extern void ks999_refreshCommercialPromotions(void);
#endif
