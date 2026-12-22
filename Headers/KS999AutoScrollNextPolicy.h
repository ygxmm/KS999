#ifndef KS999_AUTO_SCROLL_NEXT_POLICY_H
#define KS999_AUTO_SCROLL_NEXT_POLICY_H

#include <stdbool.h>
#include <stddef.h>

/* 仅描述原生 enableSwitchNextWithFeed: 同步调用中的一次读取。
 * 两个地址只用于比较；不持有对象，也不把它们带到下一次回调。
 */
typedef struct {
    const void *manager;
    const void *feed;
} KS999NextRequest;

static inline KS999NextRequest ks999_nextBegin(bool enabled, bool mainThread,
                                               const void *manager, const void *feed) {
    KS999NextRequest request = {NULL, NULL};
    if (enabled && mainThread && manager && feed) {
        request.manager = manager;
        request.feed = feed;
    }
    return request;
}

/* 在调用原 getter 前消费一次，嵌套读取不能继承本次权限。 */
static inline const void *ks999_nextTake(KS999NextRequest *request, const void *manager) {
    if (!request || !manager || request->manager != manager) return NULL;
    const void *feed = request->feed;
    request->manager = NULL;
    request->feed = NULL;
    return feed;
}

static inline bool ks999_nextMatches(const void *requested, const void *bound,
                                     const void *current, const void *manager,
                                     const void *moduleManager) {
    return requested && requested == bound && requested == current &&
           manager && manager == moduleManager;
}

static inline bool ks999_nextCanOffer(bool enabled, bool validID, bool cancelled,
                                      bool playing, bool background, bool clean,
                                      bool sceneAllows) {
    return enabled && validID && !cancelled && playing && !background && !clean && sceneAllows;
}

static inline unsigned ks999_nextLiveSkipTick(unsigned remaining, bool previewCurrent,
                                                   bool foreground) {
    if (!previewCurrent) return 0;
    if (!foreground || !remaining) return remaining;
    return remaining - 1;
}

static inline bool ks999_nextLivePreviewShouldSkip(bool enabled, bool sameOwner,
        bool sameItem, bool sameFeed, bool preview, bool detail, bool foreground,
        bool stable, bool elapsed) {
    return enabled && sameOwner && sameItem && sameFeed && preview && !detail &&
           foreground && stable && elapsed;
}

/* 只累计同一前台、稳定预览的整秒回调；切离立即作废，后台不计时。 */
enum { KS999NextLivePreviewSkipDelaySeconds = 10 };

/* 没有旧 ID 的取消只能由一次可验证的换条解除。 */
static inline bool ks999_nextClearCancel(bool hasCancel, bool validReset,
                                        bool hasOldID, bool sameID, bool replacedFeed) {
    return hasCancel && validReset && (hasOldID ? !sameID : replacedFeed);
}

/* 原生已决定从视频自动向前翻一条时，只跳过数据源明确标成直播的连续项。
 * 不访问尚未加载的索引；空值、未知卡片或直播直至列表末尾都保留原目标。 */
typedef enum { KS999NextUnknown, KS999NextLive, KS999NextWork } KS999NextKind;
typedef KS999NextKind (*KS999NextReadItem)(void *, long long);

static inline long long ks999_nextDestination(bool automatic, bool settled, long long current,
        long long target, long long count, KS999NextReadItem read, void *source) {
    if (!automatic || !settled || !read || !source || current < 0 || current >= count ||
        target != current + 1 || target >= count) return target;
    for (long long i = target; i < count; ++i) {
        KS999NextKind kind = read(source, i);
        if (kind == KS999NextWork) return i;
        if (kind != KS999NextLive) break;
    }
    return target;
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
