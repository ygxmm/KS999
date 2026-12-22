#pragma once
#ifdef __OBJC__
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
FOUNDATION_EXPORT BOOL ks999_installHotEntryHooks(void);
FOUNDATION_EXPORT BOOL ks999_hotEntryMethodMatches(Method method, const char *returnType);
FOUNDATION_EXPORT id ks999_filterHotEntryModel(id provider, id originalModel);
FOUNDATION_EXPORT void ks999_refreshHotEntryGroups(void);
// 两个入口各自维护弱引用集合，只复用原生分组去重及当前归属校验。
FOUNDATION_EXPORT void ks999_reloadSlideProviderGroups(NSHashTable *providers, BOOL (*matches)(id));
#else
#include <stdbool.h>
extern bool ks999_installHotEntryHooks(void);
extern void ks999_refreshHotEntryGroups(void);
#endif
