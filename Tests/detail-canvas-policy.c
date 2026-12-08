#include "KS999DetailCanvasPolicy.h"
#include <float.h>
#include <stdio.h>

static unsigned assertions;
static unsigned failures;

static void check(bool ok, const char *name) {
    ++assertions;
    if (!ok) {
        ++failures;
        fprintf(stderr, "FAIL: %s\n", name);
    }
}
#define CHECK(expr) check((expr), #expr)
#define COUNT(a) (sizeof(a) / sizeof((a)[0]))

static KS999DetailCanvasFacts validFacts(void) {
    return (KS999DetailCanvasFacts){
        true, true, true, true, true, true,
        393.0, 852.0, 393.0, 852.0, 34.0, 34.0
    };
}

static void testBool64(void) {
    for (unsigned mask = 0; mask < 64; ++mask) {
        KS999DetailCanvasFacts f = validFacts();
        f.enabled = (mask & 1u) != 0;
        f.mainThread = (mask & 2u) != 0;
        f.ownsContext = (mask & 4u) != 0;
        f.ordinaryMedia = (mask & 8u) != 0;
        f.transparent = (mask & 16u) != 0;
        f.fullScreenPhone = (mask & 32u) != 0;
        CHECK(ks999_detailCanvasCanNormalize(f) == (mask == 63u));
    }
}

static void testNonfinite(void) {
    const double invalid[] = {NAN, INFINITY, -INFINITY};
    for (unsigned field = 0; field < 6; ++field) {
        for (unsigned i = 0; i < COUNT(invalid); ++i) {
            KS999DetailCanvasFacts f = validFacts();
            double *fields[] = {&f.width, &f.height, &f.sourceWidth,
                               &f.sourceHeight, &f.nativeBottom, &f.sourceBottom};
            *fields[field] = invalid[i];
            CHECK(!ks999_detailCanvasCanNormalize(f));
        }
    }
}

static void testBounds(void) {
    const struct {
        double width, height, bottom;
        bool expected;
    } cases[] = {
        {393, 852, 34, true},
        {0, 852, 34, false},
        {-393, 852, 34, false},
        {2, 852, 34, false},
        {nextafter(2, INFINITY), 852, 34, true},
        {393, 0, 34, false},
        {393, -852, 34, false},
        {393, 392, 34, false},
        {393, 393, 34, false},
        {393, nextafter(393, INFINITY), 34, true},
        {393, 852, 0, false},
        {393, 852, -34, false},
        {393, 852, 2, false},
        {393, 852, nextafter(2, INFINITY), true},
        {393, 852, nextafter(426, -INFINITY), true},
        {393, 852, 426, false},
        {393, 852, nextafter(426, INFINITY), false},
        {393, 852, 852, false},
        {3, 10, 3, true}
    };
    for (unsigned i = 0; i < COUNT(cases); ++i) {
        KS999DetailCanvasFacts f = validFacts();
        f.sourceWidth = f.width = cases[i].width;
        f.sourceHeight = f.height = cases[i].height;
        f.sourceBottom = f.nativeBottom = cases[i].bottom;
        CHECK(ks999_detailCanvasCanNormalize(f) == cases[i].expected);
    }
}

static void testSourceTolerance(void) {
    const struct { double offset; bool expected; } cases[] = {
        {0, true}, {-0.5, true}, {0.5, true},
        {-0.25, true}, {0.25, true}, {-0.5001, false}, {0.5001, false}
    };
    for (unsigned field = 0; field < 3; ++field) {
        for (unsigned i = 0; i < COUNT(cases); ++i) {
            KS999DetailCanvasFacts f = validFacts();
            double *source[] = {&f.sourceWidth, &f.sourceHeight, &f.sourceBottom};
            *source[field] += cases[i].offset;
            CHECK(ks999_detailCanvasCanNormalize(f) == cases[i].expected);
        }
        for (unsigned side = 0; side < 2; ++side) {
            KS999DetailCanvasFacts f = validFacts();
            double *source[] = {&f.sourceWidth, &f.sourceHeight, &f.sourceBottom};
            *source[field] = side ? nextafter(*source[field] + 0.5, INFINITY)
                                  : nextafter(*source[field] - 0.5, -INFINITY);
            CHECK(!ks999_detailCanvasCanNormalize(f));
        }
    }
}

static void testNear(void) {
    const struct { double a, b; bool expected; } cases[] = {
        {0, 0, true}, {0, 0.5, true}, {0, -0.5, true},
        {-0.5, 0, true}, {393, 393.5, true}, {852, 851.5, true},
        {34, 34.5, true},
        {0, nextafter(0.5, INFINITY), false},
        {0, nextafter(-0.5, -INFINITY), false},
        {1, 2, false},
        {NAN, 0, false}, {INFINITY, 0, false}, {-INFINITY, 0, false},
        {NAN, NAN, false}, {INFINITY, INFINITY, false},
        {-INFINITY, -INFINITY, false},
        {DBL_MAX, DBL_MAX, true}, {-DBL_MAX, -DBL_MAX, true},
        {DBL_MAX, -DBL_MAX, false}
    };
    for (unsigned i = 0; i < COUNT(cases); ++i) {
        CHECK(ks999_detailCanvasNear(cases[i].a, cases[i].b) == cases[i].expected);
        CHECK(ks999_detailCanvasNear(cases[i].b, cases[i].a) == cases[i].expected);
    }
}

static void testContentIndependent(void) {
    /* These describe original VIDEO CONTENT, not media-canvas dimensions.
     * They intentionally cannot be passed through Facts: aspect ratio,
     * frame origin, adaptation state and playerSize are not gate fields.
     * This is a policy test, not evidence of device rendering preservation. */
    const struct {
        const char *name;
        double contentWidth, contentHeight, x, y, playerWidth, playerHeight;
        bool isFullScreenAdapted;
    } videos[] = {
        {"landscape 393x222, unadapted", 393, 222, 0, 0, 393, 222, false},
        {"landscape 393x222, nonzero origin", 393, 222, 0, 315, 393, 222, true},
        {"portrait 222x393, nonzero origin", 222, 393, 85, 34, 222, 393, false},
        {"portrait 393x699, adapted", 393, 699, 0, 0, 393, 699, true}
    };
    for (unsigned i = 0; i < COUNT(videos); ++i) {
        check(ks999_detailCanvasCanNormalize(validFacts()), videos[i].name);
    }
}

static void testConsumption(void) {
    const struct {
        bool initial, sameArguments, eligibleResult, accepted, after;
    } cases[] = {
        {false, false, false, false, false},
        {false, false, true, false, false},
        {false, true, false, false, false},
        {false, true, true, true, true},
        {true, false, true, false, true},
        {true, true, true, false, true}
    };
    for (unsigned i = 0; i < COUNT(cases); ++i) {
        bool consumed = cases[i].initial;
        CHECK(ks999_detailCanvasTakeInput(&consumed, cases[i].sameArguments,
                                         cases[i].eligibleResult)
              == cases[i].accepted);
        CHECK(consumed == cases[i].after);
    }

    /* 参数匹配但首次结果无效时保留槽位，随后有效结果只消费一次。 */
    bool consumed = false;
    CHECK(!ks999_detailCanvasTakeInput(&consumed, true, false));
    CHECK(!consumed);
    CHECK(ks999_detailCanvasTakeInput(&consumed, true, true));
    CHECK(consumed);
    CHECK(!ks999_detailCanvasTakeInput(&consumed, true, true));
    CHECK(consumed);

    /* 参数不匹配且结果无效不消费，后续匹配的有效结果仍可消费。 */
    consumed = false;
    CHECK(!ks999_detailCanvasTakeInput(&consumed, false, false));
    CHECK(!consumed);
    CHECK(ks999_detailCanvasTakeInput(&consumed, true, true));
    CHECK(consumed);

    /* CanNormalize 拒绝非有限和尺寸不匹配的结果时，不应烧掉输入槽。 */
    const unsigned rejectedCases = 2;
    for (unsigned i = 0; i < rejectedCases; ++i) {
        KS999DetailCanvasFacts f = validFacts();
        if (i == 0) {
            f.width = NAN;
        } else {
            f.sourceWidth += 1.0;
        }
        bool eligibleResult = ks999_detailCanvasCanNormalize(f);
        CHECK(!eligibleResult);
        consumed = false;
        CHECK(!ks999_detailCanvasTakeInput(&consumed, true, eligibleResult));
        CHECK(!consumed);
        CHECK(ks999_detailCanvasTakeInput(&consumed, true,
                                          ks999_detailCanvasCanNormalize(validFacts())));
        CHECK(consumed);
        CHECK(!ks999_detailCanvasTakeInput(&consumed, true,
                                           ks999_detailCanvasCanNormalize(validFacts())));
        CHECK(consumed);
    }

    CHECK(!ks999_detailCanvasTakeInput(NULL, false, false));
    CHECK(!ks999_detailCanvasTakeInput(NULL, true, false));
    CHECK(!ks999_detailCanvasTakeInput(NULL, true, true));
}

int main(void) {
    testBool64();
    testNonfinite();
    testBounds();
    testSourceTolerance();
    testNear();
    testContentIndependent();
    testConsumption();
    printf("detail-canvas-policy: %s; %u assertions, %u failures; bool64=64\n",
           failures ? "FAIL" : "PASS", assertions, failures);
    return failures ? 1 : 0;
}
