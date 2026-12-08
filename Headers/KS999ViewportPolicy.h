#pragma once
#include <math.h>
#include <stdbool.h>

// 只处理贴着已实测底栏上沿的视口，并按当前窗口坐标计算。
static inline double ks999_viewportExtension(double nativeEnd, double barTop, double barEnd) {
    if (!isfinite(nativeEnd) || !isfinite(barTop) || !isfinite(barEnd) || barEnd <= barTop ||
        fabs(nativeEnd - barTop) > 2.0 || nativeEnd >= barEnd) return 0;
    return barEnd - nativeEnd;
}

static inline bool ks999_mallOwnsBottomOffset(double nativeOffset, double barHeight) {
    return isfinite(nativeOffset) && isfinite(barHeight) && barHeight > 2.0 &&
        nativeOffset > 0 && fabs(nativeOffset - barHeight) <= 2.0;
}

// 只重算仍完整保留上一次分页尺寸的媒体，原生的不同裁剪尺寸不介入。
static inline bool ks999_mediaViewportNeedsReset(double width, double targetHeight, double previousHeight,
                                                 double mediaWidth, double mediaHeight) {
    return isfinite(width) && isfinite(targetHeight) && isfinite(previousHeight) &&
        isfinite(mediaWidth) && isfinite(mediaHeight) && width > 0 && targetHeight > 0 && previousHeight > 0 &&
        mediaWidth > 0 && mediaHeight > 0 && fabs(targetHeight - previousHeight) > 2.0 &&
        fabs(mediaWidth - width) <= 2.0 && fabs(mediaHeight - previousHeight) <= 2.0;
}

// 直接归属优先且保留原行为；否则只认当前 photo 的精确原生 pages。
static inline bool ks999_featuredPlayerBelongsToMedia(const void *media, const void *playerParent,
                                                       const void *mediaWindow, const void *playerWindow,
                                                       const void *photoPages, const void *pagesParent,
                                                       const void *pagesWindow, bool exactPagesClass,
                                                       bool playerInPages) {
    if (!media) return false;
    if (playerParent == media) return true;
    if (!mediaWindow || playerWindow != mediaWindow || pagesWindow != mediaWindow) return false;
    return photoPages && exactPagesClass && pagesParent == media && playerInPages;
}

// 画面使用全高分页。控件的有效底边保留扩展前的位置。
static inline double ks999_playerBottomInset(double nativeInset, double nativeHeight, double fullHeight) {
    if (!isfinite(nativeInset) || !isfinite(nativeHeight) || !isfinite(fullHeight) ||
        nativeInset < 0 || nativeHeight <= nativeInset || fullHeight <= nativeHeight) return nativeInset;
    return nativeInset + (fullHeight - nativeHeight);
}

// 仅调整实测与容器底边对齐的广告控件锚点。
static inline double ks999_adControlAnchorConstant(double nativeConstant, double nativeHeight, double fullHeight) {
    if (!isfinite(nativeConstant) || fabs(nativeConstant) > 0.5) return nativeConstant;
    return nativeConstant - ks999_playerBottomInset(0, nativeHeight, fullHeight);
}

// 末项仍能滑到栏上沿，系统自动计入的安全区只计算一次。
static inline double ks999_scrollBottomInset(double nativeInset, double automaticInset, double overlap) {
    if (!isfinite(nativeInset) || !isfinite(automaticInset) || !isfinite(overlap) || overlap <= 0) return nativeInset;
    return nativeInset + fmax(0, overlap - fmax(0, automaticInset));
}
