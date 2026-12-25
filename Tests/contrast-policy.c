#include "KS999ContrastPolicy.h"
#include <assert.h>
#include <stdio.h>

static void test_tone(void) {
    KS999TitleTone empty = {0};
    assert(!ks999_observeTitle(empty, NAN).hasChoice);
    for (int initial = 0; initial <= 1; ++initial) {
        double dark = ks999_pixelLuminance(106, 106, 106);
        double light = ks999_pixelLuminance(131, 131, 131);
        double a = initial ? dark : light, b = initial ? light : dark;
        KS999TitleTone t = ks999_observeTitle(empty, a);
        assert(t.hasChoice && t.white == initial);
        for (int i = 0; i < 100; ++i) {
            t = ks999_observeTitle(t, b);
            assert(t.pending && t.white == initial);
            t = ks999_observeTitle(t, a);
            assert(!t.pending && t.white == initial);
        }
        t = ks999_observeTitle(t, b);
        t = ks999_observeTitle(t, NAN);
        assert(!t.pending && t.white == initial);
        t = ks999_observeTitle(t, b);
        assert(t.pending && t.white == initial);
        t = ks999_observeTitle(t, b);
        assert(!t.pending && t.white != initial);
        assert(ks999_observeTitle(empty, a).white == initial);
        assert(ks999_observeTitle(empty, b).white != initial);
    }
    // 未选中标题不因同方向的中间灰阶变化闪动。
    for (int dark = 0; dark < 2; ++dark) {
        KS999TitleTone tone = ks999_observeTitle(empty, dark ? .04 : .8);
        double gray = ks999_titleGray(tone, false);
        for (int i = 0; i < 20; ++i) {
            tone = ks999_observeTitle(tone, dark ? (i % 2 ? .04 : .13) : (i % 2 ? .8 : .27));
            assert(ks999_titleGray(tone, false) == gray);
        }
    }
    for (int i = 0; i <= 255; i++) {
        double l = ks999_pixelLuminance(i, i, i);
        KS999TitleTone t = ks999_observeTitle(empty, l);
        double active = ks999_titleGray(t, true), inactive = ks999_titleGray(t, false);
        double ink = ks999_linearChannel(inactive * 255.0);
        assert(active == (t.white ? 1.0 : 0.0));
        assert(t.white ? inactive < active : inactive > active);
        assert((t.white ? (ink + .05) / (l + .05) : (l + .05) / (ink + .05)) > 3.0);
    }
}

static void test_backdrop(void) {
    unsigned char rgba[12][16][4] = {0};
    unsigned char *area = &rgba[1][3][0];
    assert(isnan(ks999_titleBackdrop(area, 64, 10, 10)));
    assert(isnan(ks999_titleBackdrop(area, 64, 2, 10)));
    assert(isnan(ks999_titleBackdrop(area, 16, 10, 10)));
    for (int inverse = 0; inverse < 2; ++inverse) {
        for (int y = 1; y < 11; ++y) for (int x = 3; x < 13; ++x) {
            unsigned char *p = rgba[y][x];
            p[0] = p[1] = p[2] = ((y < 4) != inverse) ? 255 : 0;
            p[3] = 255;
        }
        // 三成字框受到反色横条干扰，旧平均值足以翻色。
        assert(fabs(ks999_titleBackdrop(area, 64, 10, 10) - inverse) < 1e-6);
        for (int y = 1; y < 7; ++y) for (int x = 3; x < 13; ++x) rgba[y][x][3] = 0;
        assert(isnan(ks999_titleBackdrop(area, 64, 10, 10)));
    }
}

int main(void) {
    test_tone();
    test_backdrop();
    assert(fabs(ks999_pixelLuminance(0, 0, 0)) < 1e-8);
    assert(fabs(ks999_pixelLuminance(255, 255, 255) - 1) < 1e-8);
    assert(ks999_useWhiteTitle(0, false, false));
    assert(!ks999_useWhiteTitle(1, true, false));
    assert(ks999_useWhiteTitle(NAN, false, false));
    assert(!ks999_useWhiteTitle(NAN, false, true));
    assert(ks999_useWhiteTitle(.18, true, true));
    assert(!ks999_useWhiteTitle(.18, false, true));
    assert(ks999_useWhiteTitle(.10, false, true));
    assert(!ks999_useWhiteTitle(.50, true, true));
    for (int i = 0; i < 256; i++) {
        double l = ks999_pixelLuminance(i, i, i);
        bool white = ks999_useWhiteTitle(l, false, false);
        double ratio = white ? 1.05 / (l + .05) : (l + .05) / .05;
        assert(ratio > 4.5);
        assert(ks999_useWhiteTitle(l, white, true) == white);
        for (int previous = 0; previous <= 1; previous++) {
            white = ks999_useWhiteTitle(l, previous, true);
            ratio = white ? 1.05 / (l + .05) : (l + .05) / .05;
            assert(ratio > 3.8);
        }
    }
    bool state = true;
    for (int cycle = 0; cycle < 100; cycle++) {
        state = ks999_useWhiteTitle(.90, state, true);
        assert(!state);
        state = ks999_useWhiteTitle(.18, state, true);
        assert(!state);
        state = ks999_useWhiteTitle(.02, state, true);
        assert(state);
        state = ks999_useWhiteTitle(.18, state, true);
        assert(state);
    }
    puts("title contrast and hysteresis: pass");
}
