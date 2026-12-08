#pragma once
#import "KS999Native.h"

FOUNDATION_EXPORT BOOL ks999_installQuicksilverHooks(void);
FOUNDATION_EXPORT id ks999_runQuicksilverPhotoLayout(id owner, id feed, id (^nativeLayout)(void));
FOUNDATION_EXPORT void ks999_finishQuicksilverBottomBar(id owner);
FOUNDATION_EXPORT BOOL ks999_quicksilverOwnsBottomBar(KS999KwaiCubeBottomBar *bar);
FOUNDATION_EXPORT BOOL ks999_quicksilverPhotoScopeActive(void);
/* 只返回计划，不在此入口写临时输入或真实视图。 */
FOUNDATION_EXPORT BOOL ks999_planQuicksilverPhotoInput(id config, id model, id nativeInput, CGSize *target);
