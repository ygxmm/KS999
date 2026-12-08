#ifndef KS999_DETAIL_LAYOUT_POLICY_H
#define KS999_DETAIL_LAYOUT_POLICY_H

#include <stdint.h>
#include <stdbool.h>
#include <math.h>

typedef enum KS999DetailLayoutAction {
    KS999DetailLayoutNative = 0,
    KS999DetailLayoutCurrent = 1,
    KS999DetailLayoutRetained = 2
} KS999DetailLayoutAction;

typedef struct KS999DetailLayoutFacts {
    bool enabled;
    bool restoring;
    bool currentBinding;
    bool oldBindingSame;
    bool oldGeometryOwned;
    bool pageReady;
    bool paging;
    bool sameTarget;
    bool rejected;
} KS999DetailLayoutFacts;

/* 先应用退出条件，再优先信任当前绑定；分页保留只为原生事务提供原绑定，不跳过原生方法。 */
static inline KS999DetailLayoutAction
ks999_detailLayoutAction(KS999DetailLayoutFacts f) {
    if (!f.enabled || f.restoring || f.rejected) {
        return KS999DetailLayoutNative;
    }
    if (f.currentBinding) {
        return KS999DetailLayoutCurrent;
    }
    if (f.oldBindingSame && f.oldGeometryOwned && f.pageReady && f.paging &&
        f.sameTarget) {
        return KS999DetailLayoutRetained;
    }
    return KS999DetailLayoutNative;
}

/* 只允许当前页及紧邻整页，且原点必须匹配对应页距，拒绝远处预取卡片。 */
static inline bool
ks999_detailCanvasCanPrepareCell(uint64_t index, uint64_t currentIndex,
                                 double originOffset, double pageHeight,
                                 bool uniqueIndex) {
    if (!uniqueIndex || !isfinite(pageHeight) || pageHeight <= 2.0 ||
        !isfinite(originOffset)) {
        return false;
    }

    double expectedOffset;
    if (index == currentIndex) {
        expectedOffset = 0.0;
    } else if (index > currentIndex && index - currentIndex == 1u) {
        expectedOffset = pageHeight;
    } else if (currentIndex > index && currentIndex - index == 1u) {
        expectedOffset = -pageHeight;
    } else {
        /* 先比较再做无符号减法，避免 uint64_t 边界溢出。 */
        return false;
    }

    return fabs(originOffset - expectedOffset) <= 0.5;
}

#endif /* KS999_DETAIL_LAYOUT_POLICY_H */
