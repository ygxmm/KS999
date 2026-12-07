#include "KS999ContrastPolicy.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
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
