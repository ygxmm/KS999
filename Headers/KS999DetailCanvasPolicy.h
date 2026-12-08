#ifndef KS999_DETAIL_CANVAS_POLICY_H
#define KS999_DETAIL_CANVAS_POLICY_H

#include <stdbool.h>
#include <math.h>

typedef struct {
    bool enabled;
    bool mainThread;
    bool ownsContext;
    bool ordinaryMedia;
    bool transparent;
    bool fullScreenPhone;
    double width;
    double height;
    double sourceWidth;
    double sourceHeight;
    double nativeBottom;
    double sourceBottom;
} KS999DetailCanvasFacts;

static inline bool ks999_detailCanvasNear(double a, double b) {
    return isfinite(a) && isfinite(b) && fabs(a - b) <= 0.5;
}

/* Only the media canvas is eligible for normalization. Content aspect ratio,
 * content frame/origin, isFullScreenAdapted and playerSize are not gate inputs.
 * The caller must preserve the complete video content and playerSize. */
static inline bool ks999_detailCanvasCanNormalize(KS999DetailCanvasFacts f) {
    return f.enabled && f.mainThread && f.ownsContext && f.ordinaryMedia &&
           f.transparent && f.fullScreenPhone &&
           isfinite(f.width) && isfinite(f.height) && isfinite(f.nativeBottom) &&
           f.width > 2.0 && f.height > f.width &&
           f.nativeBottom > 2.0 && f.nativeBottom < f.height / 2.0 &&
           ks999_detailCanvasNear(f.sourceWidth, f.width) &&
           ks999_detailCanvasNear(f.sourceHeight, f.height) &&
           ks999_detailCanvasNear(f.sourceBottom, f.nativeBottom);
}

/* 仅当参数匹配且结果有效时，才消费本次输入槽。 */
static inline bool ks999_detailCanvasTakeInput(bool *consumed,
                                              bool sameArguments,
                                              bool eligibleResult) {
    if (!consumed || *consumed || !sameArguments || !eligibleResult) {
        return false;
    }
    *consumed = true;
    return true;
}

#endif /* KS999_DETAIL_CANVAS_POLICY_H */
