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

typedef struct {
    uint64_t index, currentIndex, anchorIndex;
    double hostTop, anchorTop, tableTop, pageHeight;
    bool dispatchingLifeCycle;
} KS999DetailPageGeometry;

/* 整页间距以当前卡为锚，滚动偏移只用于确认可见范围。 */
static inline bool ks999_detailCanvasCanPrepareCell(KS999DetailPageGeometry g) {
    if (g.anchorIndex != g.currentIndex || !isfinite(g.pageHeight) || g.pageHeight <= 2.0 ||
        !isfinite(g.hostTop) || !isfinite(g.anchorTop) || !isfinite(g.tableTop)) {
        return false;
    }

    // 先比较再做无符号减法，避免 uint64_t 边界溢出。
    double expectedGap;
    if (g.index == g.currentIndex) {
        expectedGap = 0.0;
    } else if (g.index > g.currentIndex && g.index - g.currentIndex == 1u) {
        expectedGap = g.pageHeight;
    } else if (g.currentIndex > g.index && g.currentIndex - g.index == 1u) {
        expectedGap = -g.pageHeight;
    } else {
        return false;
    }

    const double cellGap = g.hostTop - g.anchorTop;
    if (fabs(cellGap - expectedGap) > 0.5) return false;

    const double viewportOffset = g.tableTop - g.anchorTop;
    if (fabs(viewportOffset) <= 0.5 && fabs((g.hostTop - g.tableTop) - expectedGap) <= 0.5) {
        return true;
    }
    if (!g.dispatchingLifeCycle || expectedGap == 0.0) return false;

    // 视口须朝目标卡移动，且当前卡和目标卡各有一部分仍在视口内。
    const bool towardTarget = expectedGap > 0.0 ? viewportOffset > 0.0 : viewportOffset < 0.0;
    return towardTarget && fabs(viewportOffset) < g.pageHeight &&
        fabs(g.hostTop - g.tableTop) < g.pageHeight;
}

#endif /* KS999_DETAIL_LAYOUT_POLICY_H */
