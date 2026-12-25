#pragma once
#import "KS999Native.h"

NS_ASSUME_NONNULL_BEGIN
// 全部入口在主线程。目录含所有原生顶层按钮，包括已隐藏项；未就绪返回空数组。
// 每项包含 id、title (NSString) 和 navigation (NSNumber/BOOL)，不持有原生视图。
FOUNDATION_EXPORT NSNotificationName const KS999BottomTabCatalogDidChangeNotification;
FOUNDATION_EXPORT NSArray<NSDictionary<NSString *, id> *> *ks999_bottomTabCatalog(void);
FOUNDATION_EXPORT NSSet<NSString *> *ks999_hiddenBottomTabIDs(void);
FOUNDATION_EXPORT BOOL ks999_setBottomTabHidden(NSString *identifier, BOOL hidden,
    NSArray<NSDictionary<NSString *, id> *> *expectedCatalog);
FOUNDATION_EXPORT BOOL ks999_resetHiddenBottomTabs(void);

// 仅由已有 Cube 底栏更新入口调用，透明开关不参与按钮隐藏。
FOUNDATION_EXPORT void ks999_updateBottomTabs(KS999KwaiCubeBottomBar *bar, BOOL owned);
NS_ASSUME_NONNULL_END
