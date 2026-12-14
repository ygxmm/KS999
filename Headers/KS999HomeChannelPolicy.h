#ifndef KS999_HOME_CHANNEL_POLICY_H
#define KS999_HOME_CHANNEL_POLICY_H

#include <stdbool.h>
#include <stddef.h>

/*
 * Pure source-index plan; no preferences, native UI, selection or paging writes.
 * If native channels later shrink to an all-hidden set, fallback ONLY guarantees
 * a nonempty plan: keep current_id if present (IDs are unique), otherwise source
 * index 0. It does NOT change stored hidden IDs. Future UI must still reject a
 * user-initiated hide-all transaction; this fallback is not permission to do so.
 *
 * Caller derives hidden[i] from membership of ids[i] in the current hidden-ID
 * set; unknown stored IDs have no effect. Each call uses the complete live native
 * order, never a fixed catalog, so new/disappearing/reappearing IDs need no cache.
 * Non-hidden entries retain source order. With no hidden entries, keep all.
 * If current_id is not hidden, leave selection to native code. This helper never
 * selects a page, including when current_id is hidden or missing.
 *
 * Inputs: 1..32 unique long long IDs, one bool per ID, capacity >= count.
 * All pointers must be non-NULL and point to valid, non-overlapping storage;
 * input arrays have count entries, output array has capacity entries.
 * False on NULL, invalid count, insufficient capacity or duplicate IDs, with all
 * outputs unchanged. Inputs are never modified. On true, only kept_indices[0..
 * *kept_count) and *kept_count are written; the unused output tail is unchanged.
 */
static inline bool ks999_homeChannelPlan(const long long *ids, const bool *hidden,
                                         size_t count, long long current_id,
                                         size_t *kept_indices, size_t capacity,
                                         size_t *kept_count) {
    if (!ids || !hidden || !kept_indices || !kept_count ||
        count == 0 || count > 32 || capacity < count) return false;

    /* Validate everything before any output write. */
    for (size_t i = 0; i < count; ++i) {
        for (size_t j = 0; j < i; ++j) {
            if (ids[i] == ids[j]) return false;
        }
    }

    size_t plan[32];
    size_t planned_count = 0;
    for (size_t i = 0; i < count; ++i) {
        if (!hidden[i]) plan[planned_count++] = i;
    }
    if (planned_count == 0) {
        size_t fallback = 0;
        for (size_t i = 0; i < count; ++i) {
            if (ids[i] == current_id) {
                fallback = i;
                break;
            }
        }
        plan[planned_count++] = fallback;
    }

    /* Commit only after validation and the complete, nonempty plan. */
    for (size_t i = 0; i < planned_count; ++i) {
        kept_indices[i] = plan[i];
    }
    *kept_count = planned_count;
    return true;
}

#endif /* KS999_HOME_CHANNEL_POLICY_H */
