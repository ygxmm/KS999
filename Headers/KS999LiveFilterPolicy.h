#pragma once
#include <stdbool.h>

typedef enum {
    KS999LiveFilterOff = 0,
    KS999LiveFilterFeatured = 1,
    KS999LiveFilterAll = 2
} KS999LiveFilterMode;

// A late off event from the previous row must not clear the new selection.
static inline KS999LiveFilterMode ks999_liveFilterAfterToggle(KS999LiveFilterMode current,
                                                             KS999LiveFilterMode option, bool enabled) {
    if (option != KS999LiveFilterFeatured && option != KS999LiveFilterAll) return current;
    if (enabled) return option;
    return current == option ? KS999LiveFilterOff : current;
}

static inline bool ks999_liveFilterApplies(KS999LiveFilterMode mode, bool featured) {
    return mode == KS999LiveFilterAll || (featured && mode == KS999LiveFilterFeatured);
}
