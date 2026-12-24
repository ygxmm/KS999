#pragma once
#include <stdbool.h>
#include <stddef.h>

// 只在本次菜单确实持有该项时提交。取消/越界/复用/关闭一律不回落到转发。
typedef enum { KSSharePass, KSShareCancel, KSShareSaveOne, KSShareSaveAll } KSShareRoute;
static inline KSShareRoute ks999_shareRoute(bool ours, bool bound, bool enabled, bool fired,
                                            long long selection, size_t count) {
    if (!ours) return KSSharePass;
    if (!bound || !enabled || fired || !count) return KSShareCancel;
    if (selection == -1 && count > 1) return KSShareSaveAll;
    return selection >= 0 && (unsigned long long)selection < count ? KSShareSaveOne : KSShareCancel;
}
// 返回负值代表没有可靠的当前下标，不猜第一张。
static inline long long ks999_shareIndex(long long page, size_t count) {
    if (count == 1) return 0;
    return page >= 0 && (unsigned long long)page < count ? page : -1;
}

// Only a PhotoKit invalid-resource failure may retry another original, same-tier URL.
// A terminal error, cancellation, or exhausted candidate list must advance/finish.
static inline bool ks999_shouldRetryInvalidPhotoResource(bool cancelled, bool photoError,
                                                           long long code, size_t next,
                                                           size_t count) {
    return !cancelled && photoError && code == 3302 && next < count;
}

// 按实际像素数比较，竖片和横片使用同一规则；码率相同再看帧率与编码效率，平局保留源顺序。
typedef struct { double width, height, bitrate, quality, peak, frameRate, codec; } KS999Quality;
static inline int ks999_compareQuality(KS999Quality a, KS999Quality b) {
    double areaA = a.width * a.height, areaB = b.width * b.height;
    if (areaA != areaB) return areaA > areaB ? -1 : 1;
    if (a.bitrate != b.bitrate) return a.bitrate > b.bitrate ? -1 : 1;
    if (a.peak != b.peak) return a.peak > b.peak ? -1 : 1;
    // 同分辨率同码率时，60fps 优于 30fps；同等码率下 HEVC 优于 H.264。
    if (a.frameRate != b.frameRate) return a.frameRate > b.frameRate ? -1 : 1;
    if (a.codec != b.codec) return a.codec > b.codec ? -1 : 1;
    if (a.quality != b.quality) return a.quality > b.quality ? -1 : 1;
    return 0;
}
