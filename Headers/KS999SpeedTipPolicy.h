#pragma once
#include <stdbool.h>

// Only for a non-Cube browse page. A Cube selection mismatch is final.
static inline bool KS999SpeedTipNavigationSelected(bool direct, bool top,
                                                   bool visible, bool presented) {
    return direct && top && visible && !presented;
}

// Raw native scene facts are tested as combinations, not a precomputed
// "ordinary" boolean that could accidentally reject long-press clean-screen.
typedef struct {
    bool cleanScreen;
    bool speedGetterAvailable;
    bool longPressSpeed;
    bool updating;
    bool videoZoom;
    bool commentZoom;
    bool maintainingLease;
} KS999SpeedTipSceneFacts;

static inline bool KS999SpeedTipSceneEligible(KS999SpeedTipSceneFacts f) {
    return !f.updating && !f.videoZoom && !f.commentZoom &&
        (!f.cleanScreen || f.maintainingLease || (f.speedGetterAvailable && f.longPressSpeed));
}

// A reentrant/repeated show is not permission to recapture foreign color or
// carry an old card's clear value into a new logical/physical binding.
static inline bool KS999SpeedTipMayBeginShow(bool hasState, bool sameLogical,
    bool samePhysical, bool yielded, bool ownsClear, bool currentIsClear) {
    return !hasState || (sameLogical && samePhysical && !yielded &&
                         (!ownsClear || currentIsClear));
}

// Production predicates shared by the UIKit adapter and host tests.
typedef struct {
    bool enabled;
    bool ownerCurrent;
    bool physicalBinding;
    bool restoring;
    bool alreadyApplied;
    bool currentIsClear;
} KS999SpeedTipWriteFacts;

static inline bool KS999SpeedTipMayRedirect(KS999SpeedTipWriteFacts f) {
    return f.enabled && f.ownerCurrent && f.physicalBinding && !f.restoring &&
        (!f.alreadyApplied || f.currentIsClear);
}

static inline bool KS999SpeedTipMayRestore(bool ownsClear, bool currentIsClear,
                                           bool hasNativeColor, bool samePhysicalOwner) {
    return ownsClear && currentIsClear && hasNativeColor && samePhysicalOwner;
}
