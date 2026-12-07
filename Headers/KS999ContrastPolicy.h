#pragma once
#include <math.h>
#include <stdbool.h>

static inline double ks999_linearChannel(double value) {
    value /= 255.0;
    return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4);
}

static inline double ks999_pixelLuminance(unsigned char r, unsigned char g, unsigned char b) {
    return .2126 * ks999_linearChannel(r) + .7152 * ks999_linearChannel(g) + .0722 * ks999_linearChannel(b);
}

// 两个阈值之间沿用上一颜色，避免字幕或细碎纹理引起连续黑白闪烁。
static inline bool ks999_useWhiteTitle(double luminance, bool previousWhite, bool hasPrevious) {
    if (!isfinite(luminance) || luminance < 0 || luminance > 1) return hasPrevious ? previousWhite : true;
    if (!hasPrevious) return luminance < .179;
    if (luminance < .145) return true;
    if (luminance > .225) return false;
    return previousWhite;
}
