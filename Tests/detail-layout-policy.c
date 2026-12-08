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

static KS999DetailPageGeometry recordedFirstLayout(void) {
    return (KS999DetailPageGeometry){
        .index = 8, .currentIndex = 7, .anchorIndex = 7,
        .hostTop = 1704.0, .anchorTop = 852.0, .tableTop = 852.0 + 5.0 / 3.0,
        .pageHeight = 852.0, .dispatchingLifeCycle = true,
    };
}

static void testFirstLayoutFromCapture(void) {
    /* 同一次换卡的首算与补算共用同一绑定。旧绑定即使仍有几何也归上一条内容。 */
    KS999DetailPageGeometry geometry = recordedFirstLayout();
    KS999DetailLayoutFacts facts = retainedFacts();
    facts.oldBindingSame = false;
    facts.currentBinding = ks999_detailCanvasCanPrepareCell(geometry);
    CHECK(facts.currentBinding);
    ReplayPage page = {0};
    replayLayout(&page, facts, 852.0 - 83.0);
    CHECK(page.displayedHeight == 852.0);
    CHECK(page.originalCalls == 1 && page.normalizeWrites == 1);

    geometry.currentIndex = geometry.anchorIndex = 8;
    geometry.hostTop = geometry.anchorTop = geometry.tableTop = 852.0;
    geometry.dispatchingLifeCycle = false;
    facts.currentBinding = ks999_detailCanvasCanPrepareCell(geometry);
    CHECK(facts.currentBinding);
    replayLayout(&page, facts, 852.0 - 83.0);
    CHECK(page.displayedHeight == 852.0);
    CHECK(page.originalCalls == 2 && page.nativeFallbacks == 0);

    facts.enabled = false;
    CHECK(ks999_detailLayoutAction(facts) == KS999DetailLayoutNative);
    facts = retainedFacts();
    facts.oldBindingSame = false;
    CHECK(ks999_detailLayoutAction(facts) == KS999DetailLayoutNative);
    facts = retainedFacts();
    facts.pageReady = false;
    CHECK(ks999_detailLayoutAction(facts) == KS999DetailLayoutNative);
}

static void testAdjacentCellPreparation(void) {
    const KS999DetailPageGeometry forward = recordedFirstLayout();
    KS999DetailPageGeometry g = forward;
    g.dispatchingLifeCycle = false;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g.tableTop = g.anchorTop;
    CHECK(ks999_detailCanvasCanPrepareCell(g));
    g.hostTop += 0.5;
    CHECK(ks999_detailCanvasCanPrepareCell(g));
    g.tableTop -= 0.5;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));

    g = forward;
    g.index = 6;
    g.hostTop = 0.0;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g.tableTop = g.anchorTop - 5.0 / 3.0;
    CHECK(ks999_detailCanvasCanPrepareCell(g));
    g.tableTop = g.anchorTop;
    g.dispatchingLifeCycle = false;
    CHECK(ks999_detailCanvasCanPrepareCell(g));

    g = forward;
    g.hostTop -= 1.0;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g = forward;
    g.index = 9;
    g.hostTop = 2556.0;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g.hostTop = forward.hostTop;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g = forward;
    g.anchorIndex = 6;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g = forward;
    g.tableTop = g.hostTop;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g.tableTop += g.pageHeight;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));

    g = forward;
    g.index = g.currentIndex;
    g.hostTop = g.anchorTop;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g.tableTop = g.anchorTop;
    g.dispatchingLifeCycle = false;
    CHECK(ks999_detailCanvasCanPrepareCell(g));
    g.hostTop += 1.0;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g = forward;
    g.pageHeight = 2.0;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g.pageHeight = 0.0;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g.pageHeight = NAN;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g = forward;
    g.hostTop = INFINITY;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g = forward;
    g.anchorTop = NAN;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g = forward;
    g.tableTop = INFINITY;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g = forward;
    g.index = UINT64_MAX;
    g.currentIndex = g.anchorIndex = 0;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
    g.index = 0;
    g.currentIndex = g.anchorIndex = UINT64_MAX;
    CHECK(!ks999_detailCanvasCanPrepareCell(g));
}

int main(void) {
    testAllBooleanMasks();
    testPagingReplay();
    testNoRetentionOutsidePagingOwnership();
    testFirstLayoutFromCapture();
    testAdjacentCellPreparation();
    printf("detail-layout-policy: %s; %u assertions, %u failures; bool masks=512; production C decision/replay only (not UIKit proof)\n",
           failures ? "FAIL" : "PASS", assertions, failures);
    return failures ? 1 : 0;
}
