#ifndef KS999_AUTO_SCROLL_NEXT_POLICY_H
#define KS999_AUTO_SCROLL_NEXT_POLICY_H

#include <stdbool.h>
#include <stddef.h>

/* Internal, header-only production rules; no exported runtime API.
 * The caller serializes access and supplies exception-contained native IO.
 * A policy belongs to ONE live manager, not to the module that returns it.
 */
enum { KS999AutoScrollNextFlagCount = 2 };
typedef enum {
    KS999AutoScrollNextClean = 0,
    KS999AutoScrollNextEnableUncertain,
    KS999AutoScrollNextApplied,
    KS999AutoScrollNextReturnUncertain
} KS999AutoScrollNextWrite;

typedef struct {
    bool original;
    /* A successful read is the only proof that `original` is a native value.
     * A failed read leaves this false so the next sync retries instead of
     * treating the flag as a no-op ("native already true").
     */
    bool observed;
    KS999AutoScrollNextWrite write;
} KS999AutoScrollNextFlag;

typedef struct {
    const void *managerIdentity;
    bool enabledPeriod;
    bool activationOK;
    bool synchronizing;
    KS999AutoScrollNextFlag flags[KS999AutoScrollNextFlagCount];
} KS999AutoScrollNextPolicy;

/* Start a fresh authorization period only when the adapter has two valid,
 * matching logical feed IDs and proves that they differ from the binding's
 * remembered ID. Preserve manager identity and discard every prior-feed
 * snapshot so the next ON sync reads current live native flags. */
static inline bool ks999_autoScrollNextPolicyRebind(
    KS999AutoScrollNextPolicy *s, bool identitiesValid,
    bool identitiesMatch, bool identityChanged) {
    if (!s || !identitiesValid || !identitiesMatch || !identityChanged ||
        s->synchronizing) return false;
    s->enabledPeriod = false;
    s->activationOK = false;
    for (unsigned i = 0; i < KS999AutoScrollNextFlagCount; ++i)
        s->flags[i] = (KS999AutoScrollNextFlag){0};
    return true;
}

typedef struct {
    const void *managerIdentity;
    void *context;
    bool (*read)(void *context, unsigned flag, bool *value);
    /* false includes a throw AFTER mutation; ownership must already be dirty. */
    bool (*write)(void *context, unsigned flag, bool value);
} KS999AutoScrollNextIO;

static inline bool ks999_autoScrollNextHasDirty(const KS999AutoScrollNextPolicy *s) {
    if (!s) return false;
    for (unsigned i = 0; i < KS999AutoScrollNextFlagCount; ++i)
        if (s->flags[i].write != KS999AutoScrollNextClean) return true;
    return false;
}

static inline bool ks999_autoScrollNextReturnFlag(KS999AutoScrollNextFlag *flag,
                                                 unsigned index,
                                                 const KS999AutoScrollNextIO *io) {
    if (flag->write == KS999AutoScrollNextClean) {
        flag->observed = false; // Clean flags are observed again by a new ON period.
        return true;
    }
    bool current;
    if (!io->read(io->context, index, &current)) return false;
    /* We only ever acquire false -> true. A different live value is native
     * ownership/cancellation, not permission to replay an old snapshot.
     * No-op true values were never acquired, so native false is not undone.
     */
    if (!current || current == flag->original) {
        flag->write = KS999AutoScrollNextClean;
        flag->observed = false;
        return true;
    }
    flag->write = KS999AutoScrollNextReturnUncertain;
    if (!io->write(io->context, index, flag->original)) return false;
    flag->write = KS999AutoScrollNextClean;
    flag->observed = false;
    return true;
}

static inline bool ks999_autoScrollNextPolicySync(KS999AutoScrollNextPolicy *s,
                                                 bool enabled,
                                                 const KS999AutoScrollNextIO *io) {
    if (!s || !io || !io->managerIdentity || !io->read || !io->write) return false;
    if (s->managerIdentity && s->managerIdentity != io->managerIdentity) return false;
    s->managerIdentity = io->managerIdentity;
    if (s->synchronizing) return true;
    /* A *successful* ON period is stable: native cancel wins and no read or
     * setter is repeated until a new OFF/ON period. A period that never
     * finished activating must keep trying, otherwise one early failure (for
     * example a manager that is still being wired up) would leave the module
     * unauthorized for the whole session. Retries only touch unsettled flags;
     * a flag that already reached Applied is never replayed after a native
     * cancel.
     */
    if (enabled && s->enabledPeriod && s->activationOK) return true;
    s->synchronizing = true;
    s->enabledPeriod = enabled;
    bool ok = true;
    if (!enabled) {
        for (unsigned i = 0; i < KS999AutoScrollNextFlagCount; ++i) {
            if (!ks999_autoScrollNextReturnFlag(&s->flags[i], i, io)) ok = false;
        }
        s->activationOK = false;
    } else {
        for (unsigned i = 0; i < KS999AutoScrollNextFlagCount; ++i) {
            KS999AutoScrollNextFlag *flag = &s->flags[i];
            /* A failed prior return must not be snapshotted as native state. */
            if (flag->write == KS999AutoScrollNextReturnUncertain) {
                if (!ks999_autoScrollNextReturnFlag(flag, i, io)) ok = false;
            }
            if (flag->write == KS999AutoScrollNextApplied) continue;
            if (flag->write == KS999AutoScrollNextEnableUncertain) {
                if (io->write(io->context, i, true))
                    flag->write = KS999AutoScrollNextApplied;
                else
                    ok = false;
                continue;
            }
            /* Clean without a successful read: retry the snapshot. Clean with
             * observed == true means the native value was already true, so the
             * enhancement never owned it and must not reacquire it later.
             */
            if (flag->observed) continue;
            bool current;
            if (!io->read(io->context, i, &current)) { ok = false; continue; }
            flag->observed = true;
            flag->original = current;
            if (current) continue; // No write means no restoration ownership.
            flag->write = KS999AutoScrollNextEnableUncertain;
            if (io->write(io->context, i, true))
                flag->write = KS999AutoScrollNextApplied;
            else
                ok = false; // Preserve possible mutation even when IO throws.
        }
        s->activationOK = ok;
    }
    s->synchronizing = false;
    return ok;
}

/* Assembly belongs to one weak (componentManager, moduleContext) binding.
 * Native loadComponents: has NO hasInited gate and adopts only at its tail.
 * The adapter publishes a shared per-context pending bit before calling orig;
 * a nested/replacement owner cannot construct a second target before adoption.
 * No native object, Item flag, stage number or old module snapshot is stored.
 */
typedef struct {
    bool managed; // Pristine OFF never inspects native collections or creates state.
    bool pending;
} KS999AutoScrollNextAssemblyState;

typedef struct {
    bool inspect;
    bool keepFirstTarget;
    bool appendTarget;
    bool reserveTarget;
} KS999AutoScrollNextAssemblyPlan;

static inline bool ks999_autoScrollNextAssemblyShouldInspect(
    bool enabled, const KS999AutoScrollNextAssemblyState *state) {
    return enabled || (state && state->managed);
}

static inline KS999AutoScrollNextAssemblyPlan ks999_autoScrollNextAssemblyPolicy(
    bool enabled, const KS999AutoScrollNextAssemblyState *state,
    bool contextPending, bool foundTarget, size_t inputTargets) {
    KS999AutoScrollNextAssemblyPlan plan = { false, false, false, false };
    plan.inspect = ks999_autoScrollNextAssemblyShouldInspect(enabled, state);
    if (!plan.inspect) return plan;
    bool occupied = foundTarget || contextPending || (state && state->pending);
    plan.keepFirstTarget = !occupied && inputTargets != 0;
    plan.appendTarget = !occupied && inputTargets == 0 && enabled;
    plan.reserveTarget = plan.keepFirstTarget || plan.appendTarget;
    return plan;
}

/* Called for EVERY Item, preserving all other Item identities and ordering.
 * The ObjC adapter allocates an array copy only on a drop or append decision.
 */
static inline bool ks999_autoScrollNextAssemblyKeepItem(
    const KS999AutoScrollNextAssemblyPlan *plan, bool isTarget, size_t *seen) {
    if (!plan || !plan->inspect || !isTarget) return true;
    return (*seen)++ == 0 && plan->keepFirstTarget;
}

static inline bool ks999_autoScrollNextAssemblyBegin(
    KS999AutoScrollNextAssemblyState *state, bool *contextPending,
    bool enabled, const KS999AutoScrollNextAssemblyPlan *plan) {
    if (!state || !contextPending || !plan || !plan->inspect) return false;
    state->managed = state->managed || enabled;
    if (!plan->reserveTarget || state->pending || *contextPending) return false;
    state->pending = true;
    *contextPending = true;
    return true; // Only this invocation may release this reservation.
}

static inline void ks999_autoScrollNextAssemblyEnd(
    KS999AutoScrollNextAssemblyState *state, bool *contextPending, bool ownsPending) {
    if (!ownsPending) return;
    if (state) state->pending = false;
    if (contextPending) *contextPending = false;
}

#endif /* KS999_AUTO_SCROLL_NEXT_POLICY_H */
