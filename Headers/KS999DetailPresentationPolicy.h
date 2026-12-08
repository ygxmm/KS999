#pragma once
#include <stdbool.h>

// 观看态两项设置独立；隐藏仅取独占整栏，不满足则保留原生交互。
typedef enum {
    KS999DetailBarNative,
    KS999DetailBarTransparent,
    KS999DetailBarHidden
} KS999DetailBarMode;
static inline KS999DetailBarMode ks999_detailBarMode(bool owned, bool idle,
        bool hidePreference, bool transparentPreference, bool exclusiveBar) {
    if (!owned || !idle) return KS999DetailBarNative;
    if (hidePreference && exclusiveBar) return KS999DetailBarHidden;
    return transparentPreference ? KS999DetailBarTransparent : KS999DetailBarNative;
}

typedef struct {
    bool sameContext, sameComponent, sameParent, compatibleWindow;
    bool pluginValueOwned, sameInputBinding, isOuterBackground;
} KS999DetailBarRestoreFacts;
static inline bool ks999_detailCanRestoreBarProperty(KS999DetailBarRestoreFacts f) {
    return f.sameContext && f.sameComponent && f.sameParent && f.compatibleWindow &&
        f.pluginValueOwned && (f.isOuterBackground || f.sameInputBinding);
}
