#include "KS999AutoScrollNextPolicy.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

/* Native IO doubles exercise the exact header used by the Hook, not a second
 * policy model. ObjC exception containment/orig wiring is source-only coverage.
 */
typedef struct {
    bool values[KS999AutoScrollNextFlagCount];
    unsigned reads, writes;
    unsigned readFailures[KS999AutoScrollNextFlagCount];
    unsigned writeFailures[KS999AutoScrollNextFlagCount];
    bool mutateBeforeFailure[KS999AutoScrollNextFlagCount];
} Native;

static bool readFlag(void *context, unsigned flag, bool *value) {
    Native *native = context;
    ++native->reads;
    if (native->readFailures[flag]) { --native->readFailures[flag]; return false; }
    *value = native->values[flag];
    return true;
}

static bool writeFlag(void *context, unsigned flag, bool value) {
    Native *native = context;
    ++native->writes;
    if (native->writeFailures[flag]) {
        --native->writeFailures[flag];
        if (native->mutateBeforeFailure[flag]) native->values[flag] = value;
        return false;
    }
    native->values[flag] = value;
    return true;
}

static bool syncPolicy(KS999AutoScrollNextPolicy *policy, Native *native, bool enabled) {
    const KS999AutoScrollNextIO io = { native, native, readFlag, writeFlag };
    return ks999_autoScrollNextPolicySync(policy, enabled, &io);
}

static void partial_write_then_off(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native native = {0};
    native.writeFailures[1] = 1;
    assert(!syncPolicy(&policy, &native, true));
    assert(native.values[0] && !native.values[1]);
    assert(policy.flags[0].write == KS999AutoScrollNextApplied);
    assert(policy.flags[1].write == KS999AutoScrollNextEnableUncertain);
    assert(syncPolicy(&policy, &native, false));
    assert(!native.values[0] && !native.values[1]);
    assert(!ks999_autoScrollNextHasDirty(&policy));
    unsigned writes = native.writes;
    assert(syncPolicy(&policy, &native, false));
    assert(native.writes == writes);
}

static void setter_throws_after_mutation(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native native = {0};
    native.writeFailures[1] = 1;
    native.mutateBeforeFailure[1] = true;
    assert(!syncPolicy(&policy, &native, true));
    assert(native.values[0] && native.values[1]);
    assert(syncPolicy(&policy, &native, false));
    assert(!native.values[0] && !native.values[1]);
    assert(!ks999_autoScrollNextHasDirty(&policy));
}

static void stable_on_preserves_native_cancel(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native native = { .values = {false, true} };
    assert(syncPolicy(&policy, &native, true));
    assert(native.writes == 1); // Originally true is not acquired.
    native.values[0] = false;
    native.values[1] = false;
    unsigned reads = native.reads, writes = native.writes;
    for (unsigned i = 0; i < 100; ++i) assert(syncPolicy(&policy, &native, true));
    assert(native.reads == reads && native.writes == writes);
    assert(syncPolicy(&policy, &native, false));
    assert(!native.values[0] && !native.values[1]); // Never restore stale native true.
    assert(native.writes == writes);
}

static void off_edits_create_fresh_on_baseline(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native native = {0};
    assert(syncPolicy(&policy, &native, true));
    assert(syncPolicy(&policy, &native, false));
    native.values[0] = true; // Native edit while enhancement is OFF.
    assert(syncPolicy(&policy, &native, true));
    assert(native.values[0] && native.values[1]);
    assert(syncPolicy(&policy, &native, false));
    assert(native.values[0] && !native.values[1]);
    native.values[1] = true;
    unsigned writes = native.writes;
    assert(syncPolicy(&policy, &native, true));
    native.values[0] = false; // Originally true is native-owned, even during ON.
    assert(syncPolicy(&policy, &native, false));
    assert(!native.values[0] && native.values[1]);
    assert(native.writes == writes);
}

static void manager_a_never_writes_b(void) {
    KS999AutoScrollNextPolicy aPolicy = {0}, bPolicy = {0};
    Native a = {0}, b = { .values = {true, false} };
    assert(syncPolicy(&aPolicy, &a, true));
    KS999AutoScrollNextPolicy saved = aPolicy;
    assert(!syncPolicy(&aPolicy, &b, false));
    assert(memcmp(&saved, &aPolicy, sizeof saved) == 0);
    assert(b.reads == 0 && b.writes == 0);
    /* Runtime keeps a separate weak binding/policy for B; its routing is also
     * checked in the source contract, not claimed as a host ObjC execution.
     */
    assert(syncPolicy(&aPolicy, &a, false));
    assert(syncPolicy(&bPolicy, &b, true));
    assert(syncPolicy(&bPolicy, &b, false));
    assert(!a.values[0] && !a.values[1]);
    assert(b.values[0] && !b.values[1]);
    assert(syncPolicy(&aPolicy, &a, true));
    assert(syncPolicy(&aPolicy, &a, false));
}

static void unchanged_feed_cancel_remains_off(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native native = {0};
    assert(syncPolicy(&policy, &native, true));
    native.values[0] = native.values[1] = false; // Explicit same-feed native cancel.
    unsigned writes = native.writes;
    assert(!ks999_autoScrollNextPolicyRebind(&policy, true, true, false));
    assert(syncPolicy(&policy, &native, true));
    assert(!native.values[0] && !native.values[1]);
    assert(native.writes == writes); // Stable ON does not reacquire canceled flags.
    assert(syncPolicy(&policy, &native, false));
    assert(!native.values[0] && !native.values[1]);
    assert(native.writes == writes);
}

static void verified_feed_change_uses_fresh_live_baseline(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native native = {0};
    assert(syncPolicy(&policy, &native, true));
    native.values[0] = true;  // New feed's live native baseline differs from old.
    native.values[1] = false;
    unsigned writes = native.writes;
    assert(ks999_autoScrollNextPolicyRebind(&policy, true, true, true));
    assert(policy.managerIdentity == &native); // Feed rebind keeps manager ownership.
    assert(syncPolicy(&policy, &native, true));
    assert(native.values[0] && native.values[1]);
    assert(native.writes == writes + 1); // Only the missing false flag is enabled.
    assert(policy.flags[0].observed && policy.flags[0].original);
    assert(policy.flags[0].write == KS999AutoScrollNextClean);
    assert(policy.flags[1].observed && !policy.flags[1].original);
    assert(policy.flags[1].write == KS999AutoScrollNextApplied);
    assert(syncPolicy(&policy, &native, false));
    assert(native.values[0] && !native.values[1]); // Restore only new-feed baseline.
}

static void invalid_or_ambiguous_feed_identity_cannot_rebind(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native native = {0};
    assert(syncPolicy(&policy, &native, true));
    KS999AutoScrollNextPolicy saved = policy;
    native.values[0] = native.values[1] = false;
    unsigned writes = native.writes;
    assert(!ks999_autoScrollNextPolicyRebind(&policy, false, true, true));
    assert(!ks999_autoScrollNextPolicyRebind(&policy, true, false, true));
    assert(!ks999_autoScrollNextPolicyRebind(&policy, true, true, false));
    assert(memcmp(&saved, &policy, sizeof saved) == 0);
    assert(syncPolicy(&policy, &native, true));
    assert(!native.values[0] && !native.values[1]);
    assert(native.writes == writes); // Invalid/mismatched/same IDs preserve cancel.
}

static void rebound_policy_keeps_manager_and_off_restore_scope(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native a = {0}, b = {0};
    assert(syncPolicy(&policy, &a, true));
    a.values[0] = true;  // New feed native baseline.
    a.values[1] = false;
    assert(ks999_autoScrollNextPolicyRebind(&policy, true, true, true));
    assert(syncPolicy(&policy, &a, true));
    KS999AutoScrollNextPolicy saved = policy;
    assert(!syncPolicy(&policy, &b, false)); // A's policy cannot touch B.
    assert(memcmp(&saved, &policy, sizeof saved) == 0);
    assert(b.reads == 0 && b.writes == 0);
    assert(syncPolicy(&policy, &a, false));
    assert(a.values[0] && !a.values[1]); // OFF restores only new-feed baseline.
}

/* A partially activated period must finish on the next sync. An Applied flag
 * that native cancelled in the meantime is never reacquired; only the unsettled
 * flag is retried. Once activation succeeds the period is stable again.
 */
static void failed_activation_retries_unsettled_flag(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native native = {0};
    native.writeFailures[1] = 1;
    assert(!syncPolicy(&policy, &native, true));
    assert(native.values[0] && !native.values[1]);
    native.values[0] = false; // Native cancellation after partial activation.
    unsigned reads = native.reads, writes = native.writes;
    assert(syncPolicy(&policy, &native, true));
    assert(!native.values[0]);
    assert(native.values[1]);
    assert(native.reads == reads && native.writes == writes + 1);
    reads = native.reads; writes = native.writes;
    for (unsigned i = 0; i < 100; ++i) assert(syncPolicy(&policy, &native, true));
    assert(native.reads == reads && native.writes == writes);
    assert(syncPolicy(&policy, &native, false));
    assert(!ks999_autoScrollNextHasDirty(&policy));
}

/* A failed read must not be mistaken for "native already true"; the next sync
 * re-reads and can still acquire the flag.
 */
static void failed_read_is_retried_next_sync(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native native = {0};
    native.readFailures[0] = 1;
    assert(!syncPolicy(&policy, &native, true));
    assert(policy.flags[0].write == KS999AutoScrollNextClean);
    assert(!policy.flags[0].observed);
    assert(syncPolicy(&policy, &native, true));
    assert(native.values[0]);
    assert(policy.flags[0].write == KS999AutoScrollNextApplied);
    assert(policy.flags[0].observed);
    assert(syncPolicy(&policy, &native, false));
    assert(!native.values[0]);
    assert(!ks999_autoScrollNextHasDirty(&policy));
}

static void failed_return_keeps_only_dirty_field(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native native = {0};
    assert(syncPolicy(&policy, &native, true));
    native.writeFailures[0] = 1;
    assert(!syncPolicy(&policy, &native, false));
    assert(native.values[0] && !native.values[1]);
    assert(policy.flags[0].write == KS999AutoScrollNextReturnUncertain);
    assert(policy.flags[1].write == KS999AutoScrollNextClean);
    assert(syncPolicy(&policy, &native, false));
    assert(!native.values[0] && !native.values[1]);
    assert(!ks999_autoScrollNextHasDirty(&policy));
}

static void failed_return_after_mutation_is_reconciled(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native native = {0};
    assert(syncPolicy(&policy, &native, true));
    native.writeFailures[0] = 1;
    native.mutateBeforeFailure[0] = true;
    assert(!syncPolicy(&policy, &native, false));
    assert(!native.values[0] && !native.values[1]);
    unsigned writes = native.writes;
    assert(syncPolicy(&policy, &native, false));
    assert(native.writes == writes);
    assert(!ks999_autoScrollNextHasDirty(&policy));
}

static void failed_reads_do_not_invent_snapshots(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native native = {0};
    native.readFailures[0] = 1;
    assert(!syncPolicy(&policy, &native, true));
    assert(!native.values[0] && native.values[1]);
    assert(policy.flags[0].write == KS999AutoScrollNextClean);
    assert(syncPolicy(&policy, &native, false));
    assert(!native.values[0] && !native.values[1]);
    assert(!policy.synchronizing);
}

static void dirty_native_cancel_is_never_replayed(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native native = {0};
    assert(syncPolicy(&policy, &native, true));
    native.readFailures[0] = 1;
    assert(!syncPolicy(&policy, &native, false));
    native.values[0] = false;
    unsigned writes = native.writes;
    assert(syncPolicy(&policy, &native, false));
    assert(native.writes == writes);
    assert(!ks999_autoScrollNextHasDirty(&policy));
}

static void pristine_off_has_no_flag_io(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native native = { .values = {true, false} };
    assert(syncPolicy(&policy, &native, false));
    assert(native.reads == 0 && native.writes == 0);
    assert(native.values[0] && !native.values[1]);
}

static void reentrant_flag_sync_does_not_reacquire(void) {
    KS999AutoScrollNextPolicy policy = {0};
    Native native = {0};
    policy.synchronizing = true;
    assert(syncPolicy(&policy, &native, true));
    assert(native.reads == 0 && native.writes == 0);
    policy.synchronizing = false;
    assert(syncPolicy(&policy, &native, true));
    assert(syncPolicy(&policy, &native, false));
}

/* These execute the production assembly decisions/reservations. Native Item
 * construction, ARC adoption, ObjC throws and UIKit are NOT executed on host.
 * Their adapter/try-finally wiring is checked separately by the Python suite.
 */
static void missing_target_requests_one_native_descriptor(void) {
    KS999AutoScrollNextAssemblyState state = {0};
    bool contextPending = false;
    KS999AutoScrollNextAssemblyPlan plan = ks999_autoScrollNextAssemblyPolicy(
        true, &state, contextPending, false, 0);
    assert(plan.inspect && plan.appendTarget && plan.reserveTarget);
    assert(!plan.keepFirstTarget);
    assert(ks999_autoScrollNextAssemblyBegin(&state, &contextPending, true, &plan));
    assert(state.managed && state.pending && contextPending);
    ks999_autoScrollNextAssemblyEnd(&state, &contextPending, true);
    assert(!state.pending && !contextPending);
}

static void input_target_is_reused_and_duplicates_are_filtered(void) {
    KS999AutoScrollNextAssemblyState state = {0};
    KS999AutoScrollNextAssemblyPlan plan = ks999_autoScrollNextAssemblyPolicy(
        true, &state, false, false, 2);
    assert(plan.keepFirstTarget && plan.reserveTarget && !plan.appendTarget);
    size_t seen = 0;
    assert(ks999_autoScrollNextAssemblyKeepItem(&plan, false, &seen));
    assert(ks999_autoScrollNextAssemblyKeepItem(&plan, true, &seen));
    assert(ks999_autoScrollNextAssemblyKeepItem(&plan, false, &seen));
    assert(!ks999_autoScrollNextAssemblyKeepItem(&plan, true, &seen));
    assert(ks999_autoScrollNextAssemblyKeepItem(&plan, false, &seen));
    assert(seen == 2);
}

static void adopted_target_blocks_regular_delay_lazy_descriptors(void) {
    KS999AutoScrollNextAssemblyState state = {0};
    bool contextPending = false;
    KS999AutoScrollNextAssemblyPlan plan = ks999_autoScrollNextAssemblyPolicy(
        true, &state, false, false, 1);
    assert(ks999_autoScrollNextAssemblyBegin(&state, &contextPending, true, &plan));
    ks999_autoScrollNextAssemblyEnd(&state, &contextPending, true);
    for (unsigned stage = 0; stage < 100; ++stage) {
        plan = ks999_autoScrollNextAssemblyPolicy(true, &state, false, true, 2);
        size_t seen = 0;
        assert(!plan.appendTarget && !plan.reserveTarget);
        assert(!ks999_autoScrollNextAssemblyKeepItem(&plan, true, &seen));
        assert(!ks999_autoScrollNextAssemblyKeepItem(&plan, true, &seen));
        assert(ks999_autoScrollNextAssemblyKeepItem(&plan, false, &seen));
    }
}

static void reentrant_pending_filters_before_tail_adoption(void) {
    KS999AutoScrollNextAssemblyState state = {0};
    bool contextPending = false;
    KS999AutoScrollNextAssemblyPlan outer = ks999_autoScrollNextAssemblyPolicy(
        true, &state, false, false, 1);
    bool owns = ks999_autoScrollNextAssemblyBegin(&state, &contextPending, true, &outer);
    assert(owns);
    KS999AutoScrollNextAssemblyPlan nested = ks999_autoScrollNextAssemblyPolicy(
        true, &state, contextPending, false, 1);
    size_t seen = 0;
    assert(!nested.appendTarget && !nested.reserveTarget);
    assert(!ks999_autoScrollNextAssemblyKeepItem(&nested, true, &seen));
    bool nestedOwns = ks999_autoScrollNextAssemblyBegin(&state, &contextPending, true, &nested);
    assert(!nestedOwns);
    ks999_autoScrollNextAssemblyEnd(&state, &contextPending, nestedOwns);
    assert(state.pending && contextPending);
    ks999_autoScrollNextAssemblyEnd(&state, &contextPending, owns);
    assert(!state.pending && !contextPending);
}

static void distinct_managers_and_contexts_do_not_share_reservations(void) {
    KS999AutoScrollNextAssemblyState a = {0}, b = {0};
    bool contextA = false, contextB = false;
    KS999AutoScrollNextAssemblyPlan plan = ks999_autoScrollNextAssemblyPolicy(
        true, &a, contextA, false, 0);
    assert(ks999_autoScrollNextAssemblyBegin(&a, &contextA, true, &plan));
    plan = ks999_autoScrollNextAssemblyPolicy(true, &b, contextB, false, 0);
    assert(plan.appendTarget && plan.reserveTarget);
    assert(ks999_autoScrollNextAssemblyBegin(&b, &contextB, true, &plan));
    ks999_autoScrollNextAssemblyEnd(&a, &contextA, true);
    assert(!a.pending && b.pending && contextB);
    ks999_autoScrollNextAssemblyEnd(&b, &contextB, true);
}

static void pristine_off_preserves_every_native_item(void) {
    KS999AutoScrollNextAssemblyState state = {0};
    assert(!ks999_autoScrollNextAssemblyShouldInspect(false, &state));
    KS999AutoScrollNextAssemblyPlan plan = ks999_autoScrollNextAssemblyPolicy(
        false, &state, false, false, 2);
    size_t seen = 0;
    assert(!plan.inspect && !plan.reserveTarget && !plan.appendTarget);
    assert(ks999_autoScrollNextAssemblyKeepItem(&plan, true, &seen));
    assert(ks999_autoScrollNextAssemblyKeepItem(&plan, true, &seen));
    assert(!state.managed && !state.pending);
}

static void managed_off_filters_late_target_and_returns_flag_policy(void) {
    KS999AutoScrollNextAssemblyState state = { .managed = true };
    KS999AutoScrollNextPolicy policy = {0};
    Native native = {0};
    assert(syncPolicy(&policy, &native, true));
    KS999AutoScrollNextAssemblyPlan plan = ks999_autoScrollNextAssemblyPolicy(
        false, &state, false, true, 1);
    size_t seen = 0;
    assert(plan.inspect && !plan.appendTarget && !plan.reserveTarget);
    assert(!ks999_autoScrollNextAssemblyKeepItem(&plan, true, &seen));
    assert(syncPolicy(&policy, &native, false));
    assert(!native.values[0] && !native.values[1]);
}

static void repeated_assembly_does_not_replay_native_cancel(void) {
    KS999AutoScrollNextAssemblyState state = { .managed = true };
    KS999AutoScrollNextPolicy policy = {0};
    Native native = {0};
    assert(syncPolicy(&policy, &native, true));
    native.values[0] = native.values[1] = false;
    unsigned writes = native.writes;
    for (unsigned stage = 0; stage < 3; ++stage) {
        KS999AutoScrollNextAssemblyPlan plan = ks999_autoScrollNextAssemblyPolicy(
            true, &state, false, true, 1);
        assert(!plan.reserveTarget && !plan.appendTarget);
        assert(syncPolicy(&policy, &native, true));
    }
    assert(syncPolicy(&policy, &native, false));
    assert(native.writes == writes && !native.values[0] && !native.values[1]);
}

static void native_gate_rejection_leaves_input_target_eligible(void) {
    KS999AutoScrollNextAssemblyState state = {0};
    bool contextPending = false;
    for (unsigned attempt = 0; attempt < 2; ++attempt) {
        KS999AutoScrollNextAssemblyPlan plan = ks999_autoScrollNextAssemblyPolicy(
            true, &state, false, false, 1);
        size_t seen = 0;
        assert(!plan.appendTarget);
        assert(ks999_autoScrollNextAssemblyKeepItem(&plan, true, &seen));
        assert(ks999_autoScrollNextAssemblyBegin(&state, &contextPending, true, &plan));
        /* No adopted target: native degrade/disabled/init-nil remains authority. */
        ks999_autoScrollNextAssemblyEnd(&state, &contextPending, true);
    }
}

static void reservation_cleanup_is_safe_after_native_failure(void) {
    KS999AutoScrollNextAssemblyState state = {0};
    bool contextPending = false;
    KS999AutoScrollNextAssemblyPlan plan = ks999_autoScrollNextAssemblyPolicy(
        true, &state, false, false, 1);
    bool owns = ks999_autoScrollNextAssemblyBegin(&state, &contextPending, true, &plan);
    ks999_autoScrollNextAssemblyEnd(&state, &contextPending, owns);
    assert(!state.pending && !contextPending);
    plan = ks999_autoScrollNextAssemblyPolicy(true, &state, false, false, 1);
    assert(plan.keepFirstTarget && plan.reserveTarget);
}

static void reservation_cleanup_is_safe_after_preparation_failure(void) {
    KS999AutoScrollNextAssemblyState state = {0};
    bool contextPending = false;
    KS999AutoScrollNextAssemblyPlan plan = ks999_autoScrollNextAssemblyPolicy(
        true, &state, false, false, 0);
    bool owns = ks999_autoScrollNextAssemblyBegin(&state, &contextPending, true, &plan);
    ks999_autoScrollNextAssemblyEnd(&state, &contextPending, owns);
    assert(!state.pending && !contextPending);
    assert(ks999_autoScrollNextAssemblyPolicy(true, &state, false, false, 0).appendTarget);
}

static void replacement_owner_respects_same_context_service_and_pending(void) {
    KS999AutoScrollNextAssemblyState replacement = {0};
    KS999AutoScrollNextAssemblyPlan service = ks999_autoScrollNextAssemblyPolicy(
        true, &replacement, false, true, 1);
    size_t seen = 0;
    assert(!service.appendTarget && !service.reserveTarget);
    assert(!ks999_autoScrollNextAssemblyKeepItem(&service, true, &seen));
    KS999AutoScrollNextAssemblyPlan pending = ks999_autoScrollNextAssemblyPolicy(
        true, &replacement, true, false, 0);
    assert(!pending.appendTarget && !pending.reserveTarget);
    KS999AutoScrollNextAssemblyPlan off = ks999_autoScrollNextAssemblyPolicy(
        false, &replacement, false, false, 1);
    assert(!off.inspect); // An unrelated pristine OFF owner is not taken over.
}

#define RUN(test) do { test(); puts("PASS " #test); } while (0)
int main(void) {
    RUN(partial_write_then_off);
    RUN(setter_throws_after_mutation);
    RUN(stable_on_preserves_native_cancel);
    RUN(off_edits_create_fresh_on_baseline);
    RUN(manager_a_never_writes_b);
    RUN(unchanged_feed_cancel_remains_off);
    RUN(verified_feed_change_uses_fresh_live_baseline);
    RUN(invalid_or_ambiguous_feed_identity_cannot_rebind);
    RUN(rebound_policy_keeps_manager_and_off_restore_scope);
    RUN(failed_activation_retries_unsettled_flag);
    RUN(failed_read_is_retried_next_sync);
    RUN(failed_return_keeps_only_dirty_field);
    RUN(failed_return_after_mutation_is_reconciled);
    RUN(failed_reads_do_not_invent_snapshots);
    RUN(dirty_native_cancel_is_never_replayed);
    RUN(pristine_off_has_no_flag_io);
    RUN(reentrant_flag_sync_does_not_reacquire);
    RUN(missing_target_requests_one_native_descriptor);
    RUN(input_target_is_reused_and_duplicates_are_filtered);
    RUN(adopted_target_blocks_regular_delay_lazy_descriptors);
    RUN(reentrant_pending_filters_before_tail_adoption);
    RUN(distinct_managers_and_contexts_do_not_share_reservations);
    RUN(pristine_off_preserves_every_native_item);
    RUN(managed_off_filters_late_target_and_returns_flag_policy);
    RUN(repeated_assembly_does_not_replay_native_cancel);
    RUN(native_gate_rejection_leaves_input_target_eligible);
    RUN(reservation_cleanup_is_safe_after_native_failure);
    RUN(reservation_cleanup_is_safe_after_preparation_failure);
    RUN(replacement_owner_respects_same_context_service_and_pending);
    puts("29 production-policy cases passed (17 flags/feed + 12 assembly); ObjC/runtime lifecycle not executed");
    return 0;
}
