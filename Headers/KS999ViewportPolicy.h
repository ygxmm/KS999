#pragma once
#include <math.h>
#include <stdbool.h>

typedef struct { double width, height; } KS999ViewportSize;

// 精选评论分页尺寸准入：仅判定当前两阶段几何，不执行或调度任何写回。
static inline bool ks999_featuredCommentViewportFits(KS999ViewportSize nativeSize, KS999ViewportSize fullSize,
                                                       double barHeight, KS999ViewportSize configured,
                                                       KS999ViewportSize table, KS999ViewportSize host,
                                                       KS999ViewportSize media, bool expanded,
                                                       bool clipsTable, bool clipsHost) {
    if (!isfinite(nativeSize.width) || !isfinite(nativeSize.height) || nativeSize.width <= 0 || nativeSize.height <= 0 ||
        !isfinite(fullSize.width) || !isfinite(fullSize.height) || fullSize.width <= 0 || fullSize.height <= 0 ||
        !isfinite(configured.width) || !isfinite(configured.height) || configured.width <= 0 || configured.height <= 0 ||
        !isfinite(table.width) || !isfinite(table.height) || table.width <= 0 || table.height <= 0 ||
        !isfinite(host.width) || !isfinite(host.height) || host.width <= 0 || host.height <= 0 ||
        !isfinite(media.width) || !isfinite(media.height) || media.width <= 0 || media.height <= 0 ||
        !isfinite(barHeight) || barHeight <= 2.0 ||
        fullSize.width != nativeSize.width || configured.width != nativeSize.width ||
        table.width != nativeSize.width || host.width != nativeSize.width || media.width != nativeSize.width ||
        fabs((fullSize.height - nativeSize.height) - barHeight) > 1e-6) return false;

    if (media.height != fullSize.height) return false;
    if (expanded) {
        return configured.height == fullSize.height && table.height == fullSize.height && host.height == fullSize.height;
    }
    return clipsTable && clipsHost && configured.height == nativeSize.height &&
        table.height == nativeSize.height && host.height == nativeSize.height;
}

// Feed speed hold/rebind gate. The visible-bar call binds a weak current-card
// anchor (barHidden=false, longPressSpeed=false); the hidden-bar call may only
// borrow that same full lease after the ABI-checked speed getter is true.
typedef struct {
    bool enabled;
    bool barHidden;
    bool longPressSpeed;
    bool cleanScreenMode;
    bool speedGetterAvailable;
    bool hasLease;
    bool restored;
    bool sameBar;
    bool sameOwner;
    bool sameTable;
    bool sameConfig;
    bool tableAssociation;
    bool tableUntransformed;
    bool selectedOwner;
    bool sameWindow;
    bool sameParents;
    bool sameItem;
    bool sameModel;
    bool sameFeed;
    bool sameCell;
    bool sameDetail;
    bool sameHost;
    bool sameIndex;
    bool sameBarHeight;
    bool ordinaryDetail;
    bool video;
    bool notImage;
    bool notAd;
    KS999ViewportSize nativeSize;
    KS999ViewportSize fullSize;
    KS999ViewportSize configuredSize;
    KS999ViewportSize tableSize;
    KS999ViewportSize hostSize;
    double barHeight;
} KS999FeaturedSpeedViewportFacts;

static inline bool ks999_featuredSpeedViewportLeaseEligible(KS999FeaturedSpeedViewportFacts f) {
    // Speed may legitimately enter native clean-screen. Pure clean-screen
    // cannot capture a new anchor or borrow an existing full-height lease.
    if (!f.enabled || !f.speedGetterAvailable || f.barHidden != f.longPressSpeed ||
        (f.cleanScreenMode && !f.longPressSpeed) ||
        !f.hasLease || f.restored || !f.sameBar || !f.sameOwner || !f.sameTable ||
        !f.sameConfig || !f.tableAssociation || !f.tableUntransformed || !f.selectedOwner || !f.sameWindow ||
        !f.sameParents || !f.sameItem || !f.sameModel || !f.sameFeed || !f.sameCell ||
        !f.sameDetail || !f.sameHost || !f.sameIndex || !f.sameBarHeight ||
        !f.ordinaryDetail || !f.video || !f.notImage || !f.notAd) return false;
    if (!isfinite(f.nativeSize.width) || !isfinite(f.nativeSize.height) ||
        !isfinite(f.fullSize.width) || !isfinite(f.fullSize.height) ||
        !isfinite(f.configuredSize.width) || !isfinite(f.configuredSize.height) ||
        !isfinite(f.tableSize.width) || !isfinite(f.tableSize.height) ||
        !isfinite(f.hostSize.width) || !isfinite(f.hostSize.height) ||
        !isfinite(f.barHeight) || f.nativeSize.width <= 0 || f.nativeSize.height <= 0 ||
        f.fullSize.width <= 0 || f.fullSize.height <= 0 ||
        f.configuredSize.width <= 0 || f.configuredSize.height <= 0 ||
        f.tableSize.width <= 0 || f.tableSize.height <= 0 ||
        f.hostSize.width <= 0 || f.hostSize.height <= 0 || f.barHeight <= 2.0) return false;
    if (f.fullSize.width != f.nativeSize.width || f.configuredSize.width != f.fullSize.width ||
        f.tableSize.width != f.fullSize.width || f.hostSize.width != f.fullSize.width ||
        f.fullSize.height <= f.nativeSize.height || f.configuredSize.height != f.fullSize.height ||
        f.tableSize.height != f.fullSize.height || f.hostSize.height != f.fullSize.height ||
        fabs((f.fullSize.height - f.nativeSize.height) - f.barHeight) > 1e-6) return false;
    return true;
}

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
