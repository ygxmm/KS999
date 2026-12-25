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

typedef struct {
    bool hasChoice;
    bool white;
    bool pending;
} KS999TitleTone;

// 只喂真实取样。首次和翻页后的第一帧直接定色；同一页连续两次越过
// 滞回区才反转，失采取消待确认的反转，普通布局不算第二票。
static inline KS999TitleTone ks999_observeTitle(KS999TitleTone tone, double luminance) {
    if (!isfinite(luminance) || luminance < 0 || luminance > 1) {
        tone.pending = false;
        return tone;
    }
    bool white = ks999_useWhiteTitle(luminance, tone.white, tone.hasChoice);
    if (tone.hasChoice && white != tone.white && !tone.pending) {
        tone.pending = true;
        return tone;
    }
    tone.pending = false;
    tone.hasChoice = true;
    tone.white = white;
    return tone;
}

static inline double ks999_titleGray(KS999TitleTone tone, bool selected) {
    // 同一极性只用一档次色，避免中灰画面中未选项在两档灰度间跳动。
    if (selected) return tone.white ? 1.0 : 0.0;
    return tone.white ? .84 : .16;
}

// 字框内九块分别求均值，再取中位块。细字幕、局部高光不再拉偏整项；
// 透明区不当作黑色，少于半数字块有效则保留原有样式。
static inline double ks999_titleBackdrop(const unsigned char *rgba, int stride, int width, int height) {
    if (!rgba || width < 3 || height < 3 || width > stride / 4) return NAN;
    double tiles[9];
    int used = 0;
    for (int row = 0; row < 3; ++row) {
        int top = row * height / 3, bottom = (row + 1) * height / 3;
        for (int col = 0; col < 3; ++col) {
            int left = col * width / 3, right = (col + 1) * width / 3;
            double sum = 0;
            int count = 0;
            for (int y = top; y < bottom; ++y) {
                for (int x = left; x < right; ++x) {
                    const unsigned char *p = rgba + y * stride + x * 4;
                    if (p[3] != 255) continue;
                    sum += ks999_pixelLuminance(p[0], p[1], p[2]);
                    ++count;
                }
            }
            if (count * 2 < (right - left) * (bottom - top)) continue;
            double value = sum / count;
            int pos = used++;
            while (pos && tiles[pos - 1] > value) {
                tiles[pos] = tiles[pos - 1];
                --pos;
            }
            tiles[pos] = value;
        }
    }
    if (used < 5) return NAN;
    return (tiles[(used - 1) / 2] + tiles[used / 2]) / 2;
}
