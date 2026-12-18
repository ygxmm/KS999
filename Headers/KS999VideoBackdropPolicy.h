#pragma once
#include <stdbool.h>

// Facts are read from the live view only; no precomputed "is video" guess.
typedef struct {
    bool enabled;          // existing "video fullscreen + transparent bar" switch
    bool exactContainer;   // KSCommentFakeInputViewContainer
    bool darkBackdrop;     // opaque near-black backdrop behind the fake input
    bool overlayProgress;  // KSUnhittableView holds a visible KSGRMPlayProgressView
    bool visiblePage;      // same window, page controller is the visible browse page
    bool hidden;           // native is hiding the fake input (scrubbing hides it)
} KS999VideoBackdropFacts;

static inline bool KS999VideoBackdropEligible(KS999VideoBackdropFacts f) {
    return f.enabled && f.exactContainer && f.darkBackdrop && f.overlayProgress && f.visiblePage;
}

// Only the hide transition exposes the backdrop; a shown fake input keeps its
// own black surface, so the backdrop stays native while it is visible.
static inline bool KS999VideoBackdropShouldApply(KS999VideoBackdropFacts f) {
    return KS999VideoBackdropEligible(f) && f.hidden;
}

typedef struct {
    bool ownsClear;
    bool currentClear;
    bool sameBackdrop;
    bool hasNative;
} KS999VideoBackdropRestoreFacts;

static inline bool KS999VideoBackdropMayRestore(KS999VideoBackdropRestoreFacts f) {
    return f.ownsClear && f.sameBackdrop && f.currentClear && f.hasNative;
}