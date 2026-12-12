#pragma once
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
FOUNDATION_EXPORT BOOL ks999_installHotEntryHooks(void);
FOUNDATION_EXPORT BOOL ks999_hotEntryMethodMatches(Method method, const char *returnType);
FOUNDATION_EXPORT id ks999_filterHotEntryModel(id provider, id originalModel);
FOUNDATION_EXPORT void ks999_refreshHotEntryGroups(void);
#else
#include <stdbool.h>
extern bool ks999_installHotEntryHooks(void);
extern void ks999_refreshHotEntryGroups(void);
#endif
