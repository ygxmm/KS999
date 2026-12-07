#pragma once
#include <math.h>
#include <stdbool.h>
#include <stdint.h>

// 提前准备已挂在同一分页表中的当前卡或直接相邻卡；不跨两页或越界布局。
static inline bool ks999_liveCellCanPrepare(uint64_t index, uint64_t current, double offset, double height) {
    const uint64_t distance = index > current ? index - current : current - index;
    return distance <= 1 && isfinite(offset) && isfinite(height) && height > 2 && fabs(offset) <= height + 2;
}

// 原生已预留的 guide 高度只计一次；保留原生间距，不碰非有限或越界几何。
static inline double ks999_liveControlAnchorConstant(double nativeConstant, double extension,
                                                      double innerHeight, double guideTop) {
    if (!isfinite(nativeConstant) || !isfinite(extension) || !isfinite(innerHeight) ||
        !isfinite(guideTop) || extension <= 2 || innerHeight <= extension || guideTop < 0 ||
        guideTop > innerHeight + 2 || nativeConstant > .5 || nativeConstant <= -innerHeight) return nativeConstant;
    const double reserved = fmax(0, innerHeight - guideTop);
    return nativeConstant - fmax(0, extension - reserved);
}
