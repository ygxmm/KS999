#ifndef KS999_QUICKSILVER_POLICY_H
#define KS999_QUICKSILVER_POLICY_H
#include <stdbool.h>
#include <math.h>

/* 仅描述独立启动宿主；不借用正式首页或详情页面的资格。 */
typedef struct {
    bool enabled, mainThread, exactOwner, ownsWindow, ownsPlayer, ownsBar;
    bool sameBinding, ordinaryVideo, nonDuo, phone, returned, fallback;
    bool sameConfig, sameModelFeed, temporaryInput, fullScreenPhone;
    bool configTransparent, inputTransparent;
    double width, height, nativeWidth, nativeHeight, configSlideWidth, configSlideHeight;
    double bottom, barWidth, barTop, barHeight, sourceWidth, sourceHeight, sourceBottom;
} KS999QuicksilverFacts;

static inline bool ks999_quicksilverNear(double a, double b) {
    return isfinite(a) && isfinite(b) && fabs(a-b)<=0.5;
}
static inline bool ks999_quicksilverContextEligible(KS999QuicksilverFacts f) {
    return f.enabled && f.mainThread && f.exactOwner && f.ownsWindow && f.ownsPlayer && f.ownsBar &&
        f.sameBinding && f.ordinaryVideo && f.nonDuo && f.phone && !f.returned && !f.fallback &&
        !f.configTransparent && isfinite(f.width) && isfinite(f.height) && isfinite(f.bottom) &&
        f.width>2 && f.height>f.width && f.bottom>2 && f.bottom<f.height/2 &&
        ks999_quicksilverNear(f.nativeWidth,f.width) &&
        ks999_quicksilverNear(f.nativeHeight+f.bottom,f.height) &&
        ks999_quicksilverNear(f.configSlideWidth,f.nativeWidth) &&
        ks999_quicksilverNear(f.configSlideHeight,f.nativeHeight) &&
        ks999_quicksilverNear(f.barWidth,f.width) && ks999_quicksilverNear(f.barTop,f.nativeHeight) &&
        ks999_quicksilverNear(f.barHeight,f.bottom);
}
static inline bool ks999_quicksilverCanNormalize(KS999QuicksilverFacts f) {
    return ks999_quicksilverContextEligible(f) && f.sameConfig && f.sameModelFeed &&
        f.temporaryInput && f.fullScreenPhone && !f.inputTransparent &&
        ks999_quicksilverNear(f.sourceWidth,f.nativeWidth) &&
        ks999_quicksilverNear(f.sourceHeight,f.nativeHeight) &&
        ks999_quicksilverNear(f.sourceBottom,f.bottom);
}
/* 不合资格的第一次结果不消费槽；每个同步调用最多接收一个临时输入。 */
static inline bool ks999_quicksilverTakeInput(bool *consumed, KS999QuicksilverFacts f) {
    if (!consumed || *consumed || !ks999_quicksilverCanNormalize(f)) return false;
    *consumed=true;
    return true;
}
#endif
