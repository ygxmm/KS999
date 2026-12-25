#ifndef KS999_BOTTOM_TAB_POLICY_H
#define KS999_BOTTOM_TAB_POLICY_H

#include <stdbool.h>
#include <stddef.h>
#include <float.h>
#include <math.h>

typedef struct { bool navigation, nativeHidden, requested; } KS999TabInput;
typedef struct { bool hide; double x, width; } KS999TabSlot;

/* x、width 已扣除两侧间距。成功时仅写前 count 项，索引与输入一一对应；
 * hide 只标记插件新增的隐藏。失败不写 slots，调用方应交还原生布局。 */
static inline bool ks999_planBottomTabs(const KS999TabInput *items, size_t count,
                                        double x, double width, bool reverse,
                                        KS999TabSlot *slots) {
    enum { maxTabs = 8 };
    const double minimum = 44.0;
    /* 先约束坐标分辨率，避免大数吞掉宽度或使端点溢出。 */
    const double tolerance = 1e-6;
    const double limit = tolerance / DBL_EPSILON;
    if (!items || !slots || count == 0 || count > maxTabs ||
        !isfinite(x) || !isfinite(width) || fabs(x) > limit ||
        width < minimum || width > limit) return false;
    const double end = x + width;
    if (fabs(end) > limit) return false;

    KS999TabSlot plan[maxTabs] = {{false, 0.0, 0.0}};
    size_t visible = 0;
    bool hiding = false, navigable = false;
    for (size_t i = 0; i < count; ++i) {
        if (items[i].nativeHidden) continue;
        if (items[i].requested) {
            plan[i].hide = true;
            hiding = true;
        } else {
            ++visible;
            if (items[i].navigation) navigable = true;
        }
    }
    if (!hiding || !navigable || width < minimum * (double)visible) return false;

    /* 反向时从末项开始分配，仍从左端计算共享边界，末端精确收口。 */
    const double step = width / (double)visible;
    double left = x;
    size_t rank = 0;
    for (size_t j = 0; j < count; ++j) {
        const size_t i = reverse ? count - 1 - j : j;
        if (items[i].nativeHidden || plan[i].hide) continue;
        ++rank;
        const double right = rank == visible ? end : x + step * (double)rank;
        const double span = right - left;
        if (fabs(span - step) > tolerance) return false;
        plan[i].x = left;
        /* 总宽已足够，分数原点相减可能使恰好 44 的宽度略小。 */
        plan[i].width = span < minimum ? minimum : span;
        left = right;
    }
    for (size_t i = 0; i < count; ++i) slots[i] = plan[i];
    return true;
}

#endif /* KS999_BOTTOM_TAB_POLICY_H */
