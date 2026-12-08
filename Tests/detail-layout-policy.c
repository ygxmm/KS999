#include "KS999DetailLayoutPolicy.h"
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

static KS999DetailLayoutFacts factsFromMask(unsigned mask) {
    return (KS999DetailLayoutFacts){
        (mask & (1u << 0)) != 0, (mask & (1u << 1)) != 0,
        (mask & (1u << 2)) != 0, (mask & (1u << 3)) != 0,
        (mask & (1u << 4)) != 0, (mask & (1u << 5)) != 0,
        (mask & (1u << 6)) != 0, (mask & (1u << 7)) != 0,
        (mask & (1u << 8)) != 0
    };
}

static KS999DetailLayoutAction expectedAction(KS999DetailLayoutFacts f) {
    if (!f.enabled || f.restoring || f.rejected) return KS999DetailLayoutNative;
    if (f.currentBinding) return KS999DetailLayoutCurrent;
    if (f.oldBindingSame && f.oldGeometryOwned && f.pageReady && f.paging &&
        f.sameTarget) return KS999DetailLayoutRetained;
    return KS999DetailLayoutNative;
}

static void testAllBooleanMasks(void) {
    /* 全部 2^9 种组合，逐项核验策略优先级和精确结果。 */
    for (unsigned mask = 0; mask < 512; ++mask) {
        KS999DetailLayoutFacts f = factsFromMask(mask);
        CHECK(ks999_detailLayoutAction(f) == expectedAction(f));
    }
}

static KS999DetailLayoutFacts currentFacts(void) {
    return (KS999DetailLayoutFacts){true, false, true, false, false,
                                    true, false, true, false};
}
static KS999DetailLayoutFacts retainedFacts(void) {
    return (KS999DetailLayoutFacts){true, false, false, true, true,
                                    true, true, true, false};
}

typedef struct {
    double nativeOriginal;
    double displayedHeight;
    unsigned originalCaptures;
    unsigned normalizeWrites;
    unsigned nativeFallbacks;
    unsigned originalCalls;
    bool hasOriginal;
} ReplayPage;

/* 夹具只模拟C策略接入原生事务后的结果，不模拟UIKit、控件或渲染。 */
static void replayLayout(ReplayPage *page, KS999DetailLayoutFacts f,
                         double nativeProposedHeight) {
    const double fullscreenTarget=852.0;
    KS999DetailLayoutAction action=ks999_detailLayoutAction(f);
    ++page->originalCalls;
    if (action==KS999DetailLayoutCurrent || action==KS999DetailLayoutRetained) {
        if (!page->hasOriginal) {
            page->nativeOriginal=nativeProposedHeight;
            page->hasOriginal=true;
            ++page->originalCaptures;
        }
        page->displayedHeight=fullscreenTarget;
        ++page->normalizeWrites;
    } else {
        page->displayedHeight=nativeProposedHeight;
        if (page->hasOriginal && nativeProposedHeight!=fullscreenTarget)
            ++page->nativeFallbacks;
    }
}

static void testPagingReplay(void) {
    ReplayPage page={0};
    replayLayout(&page,currentFacts(),769.0);
    CHECK(page.hasOriginal);
    CHECK(page.nativeOriginal==769.0);
    CHECK(page.displayedHeight==852.0);
    CHECK(page.originalCaptures==1);
    CHECK(page.normalizeWrites==1);
    CHECK(page.originalCalls==1);

    /* 分页中身份和原有几何未变，旧绑定继续参与原生计算。 */
    replayLayout(&page,retainedFacts(),769.0);
    CHECK(page.displayedHeight==852.0);
    CHECK(page.nativeFallbacks==0);
    CHECK(page.originalCaptures==1);
    CHECK(page.normalizeWrites==2);
    CHECK(page.originalCalls==2);

    replayLayout(&page,currentFacts(),769.0);
    CHECK(page.displayedHeight==852.0);
    CHECK(page.nativeOriginal==769.0);
    CHECK(page.originalCaptures==1);
    CHECK(page.nativeFallbacks==0);
    CHECK(page.normalizeWrites==3);
    CHECK(page.originalCalls==3);
}

static void testNoRetentionOutsidePagingOwnership(void) {
    const struct { const char *name; unsigned clearBit; } cases[] = {
        {"stable non-current", 6}, /* paging=false */
        {"close/disabled", 0},     /* enabled=false */
        {"foreign binding", 3},   /* oldBindingSame=false */
        {"new window geometry", 4}, /* oldGeometryOwned=false */
        {"target changed", 7}     /* sameTarget=false */
    };
    for (unsigned i = 0; i < COUNT(cases); ++i) {
        KS999DetailLayoutFacts f = retainedFacts();
        unsigned maskBit = 1u << cases[i].clearBit;
        unsigned mask = 0;
        const bool fields[] = {f.enabled, f.restoring, f.currentBinding,
                               f.oldBindingSame, f.oldGeometryOwned, f.pageReady,
                               f.paging, f.sameTarget, f.rejected};
        for (unsigned bit = 0; bit < COUNT(fields); ++bit)
            if (fields[bit]) mask |= 1u << bit;
        f = factsFromMask(mask & ~maskBit);
        check(ks999_detailLayoutAction(f) == KS999DetailLayoutNative, cases[i].name);

        ReplayPage page = {0};
        replayLayout(&page, currentFacts(), 769.0);
        replayLayout(&page, f, 769.0);
        check(page.originalCaptures == 1, "native original captured only once");
        check(page.nativeFallbacks == 1, "non-retained path remains native");
        check(page.displayedHeight == 769.0, "native path keeps proposed height");
    }
}

static void testAdjacentCellPreparation(void) {
    const double h = 852.0;
    CHECK(ks999_detailCanvasCanPrepareCell(7, 7, 0.0, h, true));
    CHECK(ks999_detailCanvasCanPrepareCell(8, 7, h, h, true));
    CHECK(ks999_detailCanvasCanPrepareCell(6, 7, -h, h, true));
    CHECK(ks999_detailCanvasCanPrepareCell(8, 7, h + 0.5, h, true));
    CHECK(!ks999_detailCanvasCanPrepareCell(9, 7, 2.0 * h, h, true));
    CHECK(!ks999_detailCanvasCanPrepareCell(8, 7, 0.0, h, true));
    CHECK(!ks999_detailCanvasCanPrepareCell(8, 7, h, h, false));
    CHECK(!ks999_detailCanvasCanPrepareCell(8, 7, h, 2.0, true));
    CHECK(!ks999_detailCanvasCanPrepareCell(8, 7, h, 0.0, true));
    CHECK(!ks999_detailCanvasCanPrepareCell(8, 7, h, NAN, true));
    CHECK(!ks999_detailCanvasCanPrepareCell(8, 7, INFINITY, h, true));
    CHECK(!ks999_detailCanvasCanPrepareCell(UINT64_MAX, 0, 0.0, h, true));
    CHECK(!ks999_detailCanvasCanPrepareCell(0, UINT64_MAX, 0.0, h, true));
}

int main(void) {
    testAllBooleanMasks();
    testPagingReplay();
    testNoRetentionOutsidePagingOwnership();
    testAdjacentCellPreparation();
    printf("detail-layout-policy: %s; %u assertions, %u failures; bool masks=512; production C decision/replay only (not UIKit proof)\n",
           failures ? "FAIL" : "PASS", assertions, failures);
    return failures ? 1 : 0;
}
