#pragma once
// Shared range policy. Live and AI each own a separate persisted scope.
#include <stdbool.h>

typedef enum {
    KS999FilterOff = 0,
    KS999FilterFeatured = 1,
    KS999FilterAll = 2
} KS999FilterScope;

// A late off event from the previous row must not clear the new selection.
static inline KS999FilterScope ks999_filterAfterToggle(KS999FilterScope current,
                                                             KS999FilterScope option, bool enabled) {
    if (option != KS999FilterFeatured && option != KS999FilterAll) return current;
    if (enabled) return option;
    return current == option ? KS999FilterOff : current;
}

static inline bool ks999_filterApplies(KS999FilterScope mode, bool featured) {
    return mode == KS999FilterAll || (featured && mode == KS999FilterFeatured);
}
