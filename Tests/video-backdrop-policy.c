#include <assert.h>
#include "KS999VideoBackdropPolicy.h"

int main(void) {
    KS999VideoBackdropFacts base = {
        .enabled = true, .exactContainer = true, .darkBackdrop = true,
        .overlayProgress = true, .visiblePage = true, .hidden = true,
    };
    assert(KS999VideoBackdropEligible(base));
    assert(KS999VideoBackdropShouldApply(base));

    // Every required fact is mandatory.
    KS999VideoBackdropFacts f = base; f.enabled = false; assert(!KS999VideoBackdropEligible(f));
    f = base; f.exactContainer = false; assert(!KS999VideoBackdropEligible(f));
    f = base; f.darkBackdrop = false; assert(!KS999VideoBackdropEligible(f));
    f = base; f.overlayProgress = false; assert(!KS999VideoBackdropEligible(f));
    f = base; f.visiblePage = false; assert(!KS999VideoBackdropEligible(f));

    // Eligibility alone does not authorize a write: the input must be hiding.
    f = base; f.hidden = false;
    assert(KS999VideoBackdropEligible(f));
    assert(!KS999VideoBackdropShouldApply(f));

    // Hidden input with any missing fact stays native.
    f = base; f.hidden = true; f.overlayProgress = false;
    assert(!KS999VideoBackdropShouldApply(f));

    KS999VideoBackdropRestoreFacts r = {
        .ownsClear = true, .currentClear = true, .sameBackdrop = true, .hasNative = true,
    };
    assert(KS999VideoBackdropMayRestore(r));
    r = (KS999VideoBackdropRestoreFacts){.ownsClear = false, .currentClear = true, .sameBackdrop = true, .hasNative = true};
    assert(!KS999VideoBackdropMayRestore(r));
    r = (KS999VideoBackdropRestoreFacts){.ownsClear = true, .currentClear = false, .sameBackdrop = true, .hasNative = true};
    assert(!KS999VideoBackdropMayRestore(r));
    r = (KS999VideoBackdropRestoreFacts){.ownsClear = true, .currentClear = true, .sameBackdrop = false, .hasNative = true};
    assert(!KS999VideoBackdropMayRestore(r));
    r = (KS999VideoBackdropRestoreFacts){.ownsClear = true, .currentClear = true, .sameBackdrop = true, .hasNative = false};
    assert(!KS999VideoBackdropMayRestore(r));
    return 0;
}