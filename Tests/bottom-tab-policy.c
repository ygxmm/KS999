#include "KS999BottomTabPolicy.h"
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(expr) do { if (!(expr)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #expr); \
    exit(EXIT_FAILURE); \
} } while (0)

/* 实测 393 × 49：首页、精选、发布、消息、我。尾部哨兵用于检查越界写。 */
static const KS999TabSlot original[9] = {
    {false, 0.0, 78.6}, {false, 78.6, 78.6}, {false, 157.2, 78.6},
    {false, 235.8, 78.6}, {false, 314.4, 78.6},
    {true, -1.0, 1.0}, {true, -2.0, 2.0}, {true, -3.0, 3.0}, {true, -4.0, 4.0}
};

static unsigned bits(unsigned mask) {
    unsigned n = 0;
    for (; mask; mask >>= 1) n += mask & 1u;
    return n;
}

static void testMasks(void) {
    KS999TabInput tabs[5] = {
        {true, false, false}, {true, false, false}, {false, false, false},
        {true, false, false}, {true, false, false}
    };
    const double widths[] = {0.0, 393.0, 196.5, 131.0, 98.25};
    unsigned applied = 0, rejected = 0;
    for (unsigned mask = 0; mask < 32; ++mask) {
        for (unsigned native = 0; native < 32; ++native) {
            const unsigned hidden = mask & ~native;
            const unsigned shown = 31u & ~(native | mask);
            const bool expected = hidden != 0 && (shown & 0x1bu) != 0;
            for (unsigned i = 0; i < 5; ++i) {
                tabs[i].nativeHidden = (native & (1u << i)) != 0;
                tabs[i].requested = (mask & (1u << i)) != 0;
            }
            for (unsigned rtl = 0; rtl < 2; ++rtl) {
                KS999TabSlot out[9];
                memcpy(out, original, sizeof out);
                const bool ok = ks999_planBottomTabs(tabs, 5, 0.0, 393.0, rtl != 0, out);
                CHECK(ok == expected);
                if (!ok) {
                    ++rejected;
                    CHECK(memcmp(out, original, sizeof out) == 0);
                    continue;
                }
                ++applied;
                CHECK(memcmp(out + 5, original + 5, 4 * sizeof *out) == 0);
                const unsigned n = bits(shown);
                CHECK(n > 0 && n < 5);
                for (unsigned i = 0; i < 5; ++i) {
                    const unsigned bit = 1u << i;
                    CHECK(out[i].hide == ((hidden & bit) != 0));
                    if (!(shown & bit)) {
                        CHECK(out[i].x == 0.0 && out[i].width == 0.0);
                    } else {
                        const unsigned prior = bits(shown & (bit - 1u));
                        const unsigned position = rtl ? n - 1u - prior : prior;
                        CHECK(out[i].width == widths[n]);
                        CHECK(out[i].x == widths[n] * position);
                    }
                }
            }
        }
    }
    CHECK(applied == 1010 && rejected == 1038);
}

static void reject(const KS999TabInput *tabs, size_t n, double x, double width) {
    KS999TabSlot out[9];
    memcpy(out, original, sizeof out);
    CHECK(!ks999_planBottomTabs(tabs, n, x, width, false, out));
    CHECK(memcmp(out, original, sizeof out) == 0);
}

static void testCountsAndRotation(void) {
    /* 仅末项可导航，首项请求隐藏，验证导航角色不依赖固定索引。 */
    KS999TabInput tabs[8] = {{false, false, true}};
    KS999TabSlot out[9];
    for (size_t n = 2; n <= 8; ++n) {
        const double minimum = 44.0 * (double)(n - 1);
        const double region[][2] = {
            {0.0, 393.0}, {47.5, 757.0}, {-90.1, 671.75}, {0.1, minimum}, {0.0, 393.0}
        };
        tabs[n - 1].navigation = true;
        reject(tabs, n, 0.0, minimum - 1e-8);
        memcpy(out, original, sizeof out);
        for (size_t k = 0; k < sizeof region / sizeof *region; ++k) {
            const double x = region[k][0], width = region[k][1];
            const bool reverse = k == 1;
            CHECK(ks999_planBottomTabs(tabs, n, x, width, reverse, out));
            CHECK(memcmp(out + n, original + n, (9 - n) * sizeof *out) == 0);
            CHECK(out[0].hide && out[0].x == 0.0 && out[0].width == 0.0);
            double edge = x;
            for (size_t j = 1; j < n; ++j) {
                const KS999TabSlot s = out[reverse ? n - j : j];
                CHECK(!s.hide && s.width >= 44.0);
                CHECK(fabs(s.x - edge) < 1e-9);
                CHECK(fabs(s.width - width / (double)(n - 1)) < 1e-9);
                edge = s.x + s.width;
            }
            CHECK(fabs(edge - (x + width)) < 1e-9);
        }
        tabs[n - 1].navigation = false;
        reject(tabs, n, 0.0, 393.0);
    }
}

static void testInvalid(void) {
    const KS999TabInput tabs[9] = {{true, false, true}, {true, false, false}};
    reject(NULL, 2, 0.0, 393.0);
    CHECK(!ks999_planBottomTabs(tabs, 2, 0.0, 393.0, false, NULL));
    reject(tabs, 0, 0.0, 393.0);
    reject(tabs, 1, 0.0, 393.0);
    reject(tabs, 9, 0.0, 393.0);
    reject(tabs, SIZE_MAX, 0.0, 393.0);
    reject(tabs, 2, 0.0, -1.0);
    reject(tabs, 2, 0.0, 0.0);
    reject(tabs, 2, 4e9, 4e9); /* 单独的参数尚可，右端已超出精度限制。 */
    const double invalid[] = {NAN, INFINITY, -INFINITY, DBL_MAX, -DBL_MAX, 1e16, -1e16};
    for (size_t i = 0; i < sizeof invalid / sizeof *invalid; ++i) {
        reject(tabs, 2, invalid[i], 393.0);
        reject(tabs, 2, 0.0, invalid[i]);
    }
}

int main(void) {
    testMasks();
    testCountsAndRotation();
    testInvalid();
    puts("bottom-tab-policy: 32 x 32 x 2 masks (1010 plans, 1038 native), 2-8 tabs, rotation and invalid inputs passed");
    return 0;
}
