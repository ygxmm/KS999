#pragma once
#import "KS999Native.h"

// 用当前原生可用的导航按钮做最后一项保护；已由插件隐藏的不算原生缺失。
FOUNDATION_EXPORT BOOL ks999_bottomTabIsNativeVisible(KS999KwaiCubeBottomBar *bar, UIControl *item);

// 仅在当前主线程的原生底栏更新中调用；空目录或没有隐藏请求时撤回本模块的修改。
FOUNDATION_EXPORT void ks999_layoutBottomTabs(KS999KwaiCubeBottomBar *bar,
    NSArray<UIControl *> *items, NSArray<NSDictionary<NSString *, id> *> *rows,
    NSSet<NSString *> *hidden);
