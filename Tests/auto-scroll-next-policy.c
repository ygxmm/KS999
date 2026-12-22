#include "KS999AutoScrollNextPolicy.h"
#include <assert.h>
#include <limits.h>
#include <stdio.h>

/* 与 Hook 使用同一套 C 策略，不模拟设备派发。 */
static int a, b, manager, other;
static KS999NextRequest request(void) {
    return ks999_nextBegin(true, true, &manager, &a);
}

static void disabled_and_off_main_leave_native(void) {
    KS999NextRequest r = ks999_nextBegin(false, true, &manager, &a);
    assert(!ks999_nextTake(&r,&manager));
    r = ks999_nextBegin(true,false,&manager,&a);
    assert(!ks999_nextTake(&r,&manager));
}
static void missing_binding_does_not_grant(void) {
    KS999NextRequest r = ks999_nextBegin(true,true,&manager,NULL);
    assert(!ks999_nextTake(&r,&manager));
    r=ks999_nextBegin(true,true,NULL,&a);
    assert(!ks999_nextTake(&r,NULL));
    assert(!ks999_nextTake(NULL,&manager));
}
static void same_request_only_once(void) {
    KS999NextRequest r = request();
    assert(!ks999_nextTake(&r,&other));
    assert(ks999_nextTake(&r,&manager)==&a);
    assert(!ks999_nextTake(&r,&manager));
}
static void nested_calls_do_not_borrow_outer_context(void) {
    KS999NextRequest outer=request(), saved=outer;
    outer=ks999_nextBegin(true,true,&other,&b);
    assert(!ks999_nextTake(&outer,&manager));
    assert(ks999_nextTake(&outer,&other)==&b);
    outer=saved;
    assert(ks999_nextTake(&outer,&manager)==&a);
}
static void callbacks_require_current_manager_and_exact_work(void) {
    assert(ks999_nextMatches(&a,&a,&a,&manager,&manager));
    assert(!ks999_nextMatches(&a,&b,&a,&manager,&manager));
    assert(!ks999_nextMatches(&a,&a,&b,&manager,&manager));
    assert(!ks999_nextMatches(&a,&a,&a,&manager,&other));
    assert(!ks999_nextMatches(NULL,NULL,NULL,&manager,&manager));
    assert(!ks999_nextMatches(&a,&a,&a,NULL,NULL));
}
static void no_initial_id_then_a_b_a(void) {
    assert(!ks999_nextCanOffer(true,false,false,true,false,false,true));
    int *feeds[]={&a,&b,&a};
    for(unsigned n=0;n<3;++n){
        KS999NextRequest r=ks999_nextBegin(true,true,&manager,feeds[n]);
        assert(ks999_nextMatches(ks999_nextTake(&r,&manager),feeds[n],feeds[n],&manager,&manager));
        assert(ks999_nextCanOffer(true,true,false,true,false,false,true));
        assert(!ks999_nextTake(&r,&manager));
    }
}
static void every_scene_gate_is_required(void) {
    unsigned accepted=0;
    for(unsigned n=0;n<128;n++){
        bool yes=ks999_nextCanOffer(n&1,n&2,n&4,n&8,n&16,n&32,n&64);
        assert(yes==(n==(1+2+8+64)));
        accepted+=yes;
    }
    assert(accepted==1);
}
static void cancel_is_not_a_tip_reset(void) {
    assert(!ks999_nextClearCancel(true,true,true,true,true));
    assert(!ks999_nextClearCancel(true,false,true,false,true));
    assert(!ks999_nextClearCancel(true,true,false,false,false));
    assert(ks999_nextClearCancel(true,true,false,false,true));
    assert(ks999_nextClearCancel(true,true,true,false,false));
    assert(!ks999_nextClearCancel(false,true,true,false,true));
}
static void same_feed_cancel_then_rebind(void) {
    bool cancelled=true;
    for(int n=0;n<8;n++){
        if(ks999_nextClearCancel(cancelled,true,true,true,false))cancelled=false;
        assert(!ks999_nextCanOffer(true,true,cancelled,true,false,false,true));
    }
    if(ks999_nextClearCancel(cancelled,true,true,false,true))cancelled=false;
    assert(ks999_nextCanOffer(true,true,cancelled,true,false,false,true));
}

static void each_live_preview_gets_its_own_ten_seconds(void) {
    assert(ks999_nextLivePlaybackDestination(0,4)==1);
    assert(ks999_nextLivePlaybackDestination(1,4)==2);
    assert(ks999_nextLivePlaybackDestination(2,4)==3);
    assert(ks999_nextLivePlaybackDestination(3,4)==-1);
    assert(ks999_nextLivePlaybackDestination(-1,4)==-1);
    assert(ks999_nextLivePlaybackDestination(LLONG_MAX,LLONG_MAX)==-1);
}

/* These execute the production assembly decisions/reservations. Native Item
 * construction, ARC adoption, ObjC throws and UIKit are NOT executed on host.
 * Their adapter/try-finally wiring is checked separately by the Python suite.
 */
static void live_timer_waits_until_same_row_settles(void) {
    assert(ks999_nextLiveTimerDisposition(true,true,true,true,false,false,true,true,false,false)==KS999NextLiveWait);
    assert(ks999_nextLiveTimerDisposition(true,true,true,true,false,false,true,true,false,true)==KS999NextLiveWait);
    assert(ks999_nextLiveTimerDisposition(true,true,true,true,false,false,true,false,true,true)==KS999NextLiveWait);
    assert(ks999_nextLiveTimerDisposition(true,true,true,true,false,false,true,true,true,false)==KS999NextLiveWait);
    assert(ks999_nextLiveTimerDisposition(true,true,true,true,false,false,true,true,true,true)==KS999NextLiveCount);
}
static void live_timer_cancels_when_preview_ownership_is_lost(void) {
    assert(ks999_nextLiveTimerDisposition(false,true,true,true,false,false,true,true,true,true)==KS999NextLiveStop);
    assert(ks999_nextLiveTimerDisposition(true,false,true,true,false,false,true,true,true,true)==KS999NextLiveStop);
    assert(ks999_nextLiveTimerDisposition(true,true,false,true,false,false,true,true,true,true)==KS999NextLiveStop);
    assert(ks999_nextLiveTimerDisposition(true,true,true,false,false,false,true,true,true,true)==KS999NextLiveStop);
    assert(ks999_nextLiveTimerDisposition(true,true,true,true,true,false,true,true,true,true)==KS999NextLiveStop);
    assert(ks999_nextLiveTimerDisposition(true,true,true,true,false,true,true,true,true,true)==KS999NextLiveStop);
    assert(ks999_nextLiveTimerDisposition(true,true,true,true,false,false,false,true,true,true)==KS999NextLiveStop);
}
static void live_preview_getter_schedules_only_missing_current_timer(void) {
    assert(ks999_nextLivePreviewShouldScheduleStart(true,true,true,true,false,false));
    assert(!ks999_nextLivePreviewShouldScheduleStart(false,true,true,true,false,false));
    assert(!ks999_nextLivePreviewShouldScheduleStart(true,false,true,true,false,false));
    assert(!ks999_nextLivePreviewShouldScheduleStart(true,true,false,true,false,false));
    assert(!ks999_nextLivePreviewShouldScheduleStart(true,true,true,false,false,false));
    assert(!ks999_nextLivePreviewShouldScheduleStart(true,true,true,true,true,false));
    assert(!ks999_nextLivePreviewShouldScheduleStart(true,true,true,true,false,true));
}
static void live_preview_timer_counts_only_active_ticks(void) {
    unsigned remaining = KS999NextLivePreviewSkipDelaySeconds;
    for (unsigned tick = 0; tick < KS999NextLivePreviewSkipDelaySeconds; ++tick)
        remaining = ks999_nextLiveSkipTick(remaining, true, true);
    assert(remaining == 0);
    assert(ks999_nextLiveSkipTick(10, true, false) == 10);
    assert(ks999_nextLiveSkipTick(10, false, true) == 0);
    assert(ks999_nextLiveSkipTick(0, true, true) == 0);
}
static void live_preview_timer_requires_same_visible_preview(void) {
    assert(ks999_nextLivePreviewShouldSkip(true,true,true,true,true,false,true,true,true));
    assert(!ks999_nextLivePreviewShouldSkip(false,true,true,true,true,false,true,true,true));
    assert(!ks999_nextLivePreviewShouldSkip(true,false,true,true,true,false,true,true,true));
    assert(!ks999_nextLivePreviewShouldSkip(true,true,false,true,true,false,true,true,true));
    assert(!ks999_nextLivePreviewShouldSkip(true,true,true,false,true,false,true,true,true));
    assert(!ks999_nextLivePreviewShouldSkip(true,true,true,true,false,false,true,true,true));
    assert(!ks999_nextLivePreviewShouldSkip(true,true,true,true,true,true,true,true,true));
    assert(!ks999_nextLivePreviewShouldSkip(true,true,true,true,true,false,false,true,true));
    assert(!ks999_nextLivePreviewShouldSkip(true,true,true,true,true,false,true,false,true));
    assert(!ks999_nextLivePreviewShouldSkip(true,true,true,true,true,false,true,true,false));
}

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

static void managed_off_filters_late_target(void) {
    KS999AutoScrollNextAssemblyState state = { .managed = true };
    KS999AutoScrollNextAssemblyPlan plan = ks999_autoScrollNextAssemblyPolicy(
        false, &state, false, true, 1);
    size_t seen = 0;
    assert(plan.inspect && !plan.appendTarget && !plan.reserveTarget);
    assert(!ks999_autoScrollNextAssemblyKeepItem(&plan, true, &seen));
    KS999NextRequest r=ks999_nextBegin(false,true,&manager,&a);
    assert(!ks999_nextTake(&r,&manager));
}

static void repeated_assembly_does_not_replay_native_cancel(void) {
    KS999AutoScrollNextAssemblyState state = { .managed = true };
    for (unsigned stage = 0; stage < 3; ++stage) {
        KS999AutoScrollNextAssemblyPlan plan = ks999_autoScrollNextAssemblyPolicy(
            true, &state, false, true, 1);
        assert(!plan.reserveTarget && !plan.appendTarget);
        assert(!ks999_nextCanOffer(true,true,true,true,false,false,true));
    }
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
    RUN(disabled_and_off_main_leave_native);
    RUN(missing_binding_does_not_grant);
    RUN(same_request_only_once);
    RUN(nested_calls_do_not_borrow_outer_context);
    RUN(callbacks_require_current_manager_and_exact_work);
    RUN(no_initial_id_then_a_b_a);
    RUN(every_scene_gate_is_required);
    RUN(cancel_is_not_a_tip_reset);
    RUN(same_feed_cancel_then_rebind);
    RUN(each_live_preview_gets_its_own_ten_seconds);
    RUN(live_timer_waits_until_same_row_settles);
    RUN(live_timer_cancels_when_preview_ownership_is_lost);
    RUN(live_preview_getter_schedules_only_missing_current_timer);
    RUN(live_preview_timer_counts_only_active_ticks);
    RUN(live_preview_timer_requires_same_visible_preview);
    RUN(missing_target_requests_one_native_descriptor);
    RUN(input_target_is_reused_and_duplicates_are_filtered);
    RUN(adopted_target_blocks_regular_delay_lazy_descriptors);
    RUN(reentrant_pending_filters_before_tail_adoption);
    RUN(distinct_managers_and_contexts_do_not_share_reservations);
    RUN(pristine_off_preserves_every_native_item);
    RUN(managed_off_filters_late_target);
    RUN(repeated_assembly_does_not_replay_native_cancel);
    RUN(native_gate_rejection_leaves_input_target_eligible);
    RUN(reservation_cleanup_is_safe_after_native_failure);
    RUN(reservation_cleanup_is_safe_after_preparation_failure);
    RUN(replacement_owner_respects_same_context_service_and_pending);
    puts("27 production-policy cases passed (15 live/decision + 12 assembly); ObjC/runtime lifecycle not executed");
    return 0;
}
