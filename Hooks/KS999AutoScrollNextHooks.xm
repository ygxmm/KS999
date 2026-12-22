#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>
#import <limits.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>
#import "KS999Config.h"
#import "KS999AutoScrollNextPolicy.h"

static BOOL ks999_autoScrollNextHasEncoding(Class cls, SEL selector,
                                              BOOL classMethod,
                                              const char *expected) {
    if (!cls || !selector || !expected) return NO;
    Method method = classMethod ? class_getClassMethod(cls, selector)
                                : class_getInstanceMethod(cls, selector);
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, expected) == 0;
}

typedef id (*KS999AutoScrollNextManagerIMP)(id, SEL);

static Class ks999_autoScrollNextModuleClass;
static Class ks999_autoScrollNextTipsClass;
static Class ks999_autoScrollNextComponentManagerClass;
static Class ks999_autoScrollNextControllerClass;
static Class ks999_autoScrollNextItemClass;
static Class ks999_nextLiveItemClass;
static Class ks999_nextEmbedClass;
static BOOL ks999_nextLiveInstalled;

@interface KS999AutoScrollNextAssemblyBinding : NSObject {
@public
    KS999AutoScrollNextAssemblyState assembly;
}
@property (nonatomic, weak) id moduleContext;
@end
@implementation KS999AutoScrollNextAssemblyBinding
@end

/* Context scope only reserves in-flight work. It never owns a native module or
 * manager, and a different context cannot inherit another owner's reservation.
 */
@interface KS999AutoScrollNextAssemblyContext : NSObject {
@public
    bool pending;
}
@end
@implementation KS999AutoScrollNextAssemblyContext
@end

static char ks999_autoScrollNextAssemblyBindingKey;
static char ks999_autoScrollNextAssemblyContextKey;

/* PID 8629, 14.11.20/10129: the live feed has no legacy initializer/modules;
 * Groot owns 174 components. Its loadComponents: constructs from Item.cls,
 * honors native degrade/disabled/init/setup/modInit, then strongly adopts at the
 * TAIL. There is no hasInited guard here, even for the SAME Item. The inactive
 * legacy entry was removed rather than manually constructing native modules.
 * Descriptor creation below is NOT module construction; native lifecycle and
 * deallocation remain entirely with this manager. No stage flags are a proof
 * of class uniqueness, and no lazy service lookup is performed.
 */
static BOOL ks999_autoScrollNextReadObject(id object, const char *name, id *value) {
    SEL selector = sel_registerName(name);
    if (!object || !ks999_autoScrollNextHasEncoding(
            object_getClass(object), selector, NO, "@16@0:8")) return NO;
    *value = ((KS999AutoScrollNextManagerIMP)objc_msgSend)(object, selector);
    return YES; // Preparation/post-adoption callers contain enhancement throws.
}

static BOOL ks999_autoScrollNextIsTargetClass(Class cls) {
    for (Class candidate = cls; candidate; candidate = class_getSuperclass(candidate))
        if (candidate == ks999_autoScrollNextModuleClass) return YES;
    return NO;
}

static BOOL ks999_autoScrollNextReadItemClass(id item, Class *value) {
    SEL selector = sel_registerName("cls");
    /* #16@0:8 is the EXPECTED Class getter ABI, not a claimed live observation.
     * Unknown encodings fail open to the original native input, without calls.
     */
    if (![item isKindOfClass:ks999_autoScrollNextItemClass] ||
        !ks999_autoScrollNextHasEncoding(object_getClass(item), selector, NO,
                                         "#16@0:8")) return NO;
    Class cls = ((Class (*)(id, SEL))objc_msgSend)(item, selector);
    if (!object_isClass(cls)) return NO;
    *value = cls;
    return YES;
}

static BOOL ks999_autoScrollNextReadCollections(id owner, id moduleContext,
                                                NSArray **components,
                                                NSDictionary **services) {
    id owned = nil, serviceBus = nil, registered = nil;
    if (!ks999_autoScrollNextReadObject(owner, "components", &owned) ||
        (owned && ![owned isKindOfClass:[NSArray class]]) ||
        !ks999_autoScrollNextReadObject(moduleContext, "serviceBus", &serviceBus)) return NO;
    if (serviceBus &&
        !ks999_autoScrollNextReadObject(serviceBus, "allServicesDict", &registered)) return NO;
    if (registered && ![registered isKindOfClass:[NSDictionary class]]) return NO;
    *components = owned;
    *services = registered;
    return YES;
}

static BOOL ks999_autoScrollNextTargetInCollection(NSArray *objects) {
    for (id object in objects)
        if ([object isKindOfClass:ks999_autoScrollNextModuleClass]) return YES;
    return NO;
}

static void ks999_autoScrollNextFinishAssembly(KS999AutoScrollNextAssemblyBinding *binding,
                                               KS999AutoScrollNextAssemblyContext *scope,
                                               BOOL ownsPending) {
    if (!binding || !scope) return;
    ks999_autoScrollNextAssemblyEnd(&binding->assembly, &scope->pending, ownsPending);
}

static id ks999_autoScrollNextPrepareComponents(id owner, id items,
    KS999AutoScrollNextAssemblyBinding **outBinding,
    KS999AutoScrollNextAssemblyContext **outScope, BOOL *ownsPending) {
    if (!NSThread.isMainThread) return items;
    BOOL enabled = ks999_isAutoScrollNextEnabled();
    KS999AutoScrollNextAssemblyBinding *binding =
        objc_getAssociatedObject(owner, &ks999_autoScrollNextAssemblyBindingKey);
    if (!ks999_autoScrollNextAssemblyShouldInspect(
            enabled, binding ? &binding->assembly : NULL)) return items;
    /* Pristine OFF stops above: no context/components/service/Item getters,
     * descriptors, state allocation, flag reads/setters or configuration edits.
     */
    if (![owner isKindOfClass:ks999_autoScrollNextComponentManagerClass] ||
        ![items isKindOfClass:[NSArray class]] ||
        !ks999_autoScrollNextHasEncoding(object_getClass(owner),
            sel_registerName("loadComponents:"), NO, "v24@0:8@16")) return items;
    id factoryContext = nil, moduleContext = nil, nativeOwner = nil;
    if (!ks999_autoScrollNextReadObject(owner, "context", &factoryContext) ||
        !ks999_autoScrollNextReadObject(factoryContext, "moduleContext", &moduleContext) ||
        ![moduleContext isKindOfClass:ks999_autoScrollNextControllerClass] ||
        !ks999_autoScrollNextReadObject(moduleContext, "componentManager", &nativeOwner) ||
        nativeOwner != owner) return items;
    if (binding && binding.moduleContext != moduleContext) {
        if (!enabled) return items; // Old context policy never authorizes a new one.
        binding = nil;
    }
    if (!ks999_autoScrollNextHasEncoding(ks999_autoScrollNextItemClass,
            sel_registerName("cls"), NO, "#16@0:8")) return items;
    NSArray *components = nil;
    NSDictionary *services = nil;
    if (!ks999_autoScrollNextReadCollections(owner, moduleContext,
                                             &components, &services)) return items;
    NSUInteger inputTargets = 0;
    for (id item in (NSArray *)items) {
        Class cls = Nil;
        if (!ks999_autoScrollNextReadItemClass(item, &cls)) return items;
        if (ks999_autoScrollNextIsTargetClass(cls)) ++inputTargets;
    }
    BOOL foundTarget = ks999_autoScrollNextTargetInCollection(components) ||
        ks999_autoScrollNextTargetInCollection(services.allValues);
    if (!binding) {
        binding = [KS999AutoScrollNextAssemblyBinding new];
        binding.moduleContext = moduleContext;
    }
    KS999AutoScrollNextAssemblyContext *scope =
        objc_getAssociatedObject(moduleContext, &ks999_autoScrollNextAssemblyContextKey);
    if (!scope) scope = [KS999AutoScrollNextAssemblyContext new];
    KS999AutoScrollNextAssemblyPlan plan = ks999_autoScrollNextAssemblyPolicy(
        enabled, &binding->assembly, scope->pending, foundTarget, inputTargets);
    NSMutableArray *result = nil;
    NSUInteger index = 0, removed = 0;
    size_t seen = 0;
    for (id item in (NSArray *)items) {
        Class cls = Nil;
        if (!ks999_autoScrollNextReadItemClass(item, &cls)) return items;
        if (!ks999_autoScrollNextAssemblyKeepItem(
                &plan, ks999_autoScrollNextIsTargetClass(cls), &seen)) {
            if (!result) result = [items mutableCopy];
            [result removeObjectAtIndex:index - removed];
            ++removed;
        }
        ++index;
    }
    if (plan.appendTarget) {
        /* Proven native descriptor factory ABI @24@0:8#16. Passing an Item,
         * NOT a Class/module array, lets native policy decide whether to init.
         */
        id descriptor = ((id (*)(id, SEL, Class))objc_msgSend)(
            ks999_autoScrollNextItemClass, sel_registerName("itemWithClass:"),
            ks999_autoScrollNextModuleClass);
        Class cls = Nil;
        if (!ks999_autoScrollNextReadItemClass(descriptor, &cls) ||
            cls != ks999_autoScrollNextModuleClass) return items;
        if (!result) result = [items mutableCopy];
        [result addObject:descriptor];
    }
    /* Publish associations/out-parameters before the no-throw C reservation.
     * The native loop may reenter BEFORE components adopts at the method tail.
     * This call owns only its pending bit, not a native instance or Item flags.
     */
    objc_setAssociatedObject(owner, &ks999_autoScrollNextAssemblyBindingKey,
                             binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(moduleContext, &ks999_autoScrollNextAssemblyContextKey,
                             scope, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    *outBinding = binding;
    *outScope = scope;
    *ownsPending = ks999_autoScrollNextAssemblyBegin(
        &binding->assembly, &scope->pending, enabled, &plan);
    return result ?: items;
}

/* 14.11.20/10129：原生 TipsManager 校验 feed 后才读取 needSwitchNext。
 * 不修改提示相关标志，也不在播放进度、装配或换条时写入播放状态。
 */
@protocol KS999NextManagerAccess <NSObject>
- (id)delegate;
- (id)feed;
@end

@protocol KS999NextModuleAccess <NSObject>
- (id)manager;
- (id)currentFeed;
- (BOOL)isPlay;
- (BOOL)isEnterBackground;
- (BOOL)inCleanScreenMode;
- (BOOL)checkAutoPlayEnable;
@end

static __thread KS999NextRequest ks999_nextRequest;
static char ks999_nextCancelKey;

static NSString *ks999_nextFeedID(id feed) {
    id value = nil;
    if (!ks999_autoScrollNextReadObject(feed, "feedIdString", &value) ||
        ![value isKindOfClass:[NSString class]] || ![(NSString *)value length]) return nil;
    return value;
}

/* 只记用户取消，不把原生 resetFlags、隐藏提示或重播误认作取消。 */
static void ks999_nextCancel(id<KS999NextManagerAccess> owner) {
    @try {
        if (!ks999_isAutoScrollNextEnabled() || !NSThread.isMainThread ||
            object_getClass(owner) != ks999_autoScrollNextTipsClass) return;
        // 每次取消都单独存一份标记，旧 reset 回调不能清除重入产生的新取消。
        NSString *token = [(ks999_nextFeedID([owner feed]) ?: @"") mutableCopy];
        objc_setAssociatedObject(owner, &ks999_nextCancelKey, token, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } @catch (__unused NSException *exception) {
        // 不阻断快手自己的取消操作。
    }
}

static NSString *ks999_nextCancelledID(id owner) {
    return objc_getAssociatedObject(owner, &ks999_nextCancelKey);
}

static void ks999_nextDidReset(id<KS999NextManagerAccess> owner, id feed,
                                NSString *token, BOOL replaced) {
    @try {
        if (!token || ks999_nextCancelledID(owner) != token || !feed || [owner feed] != feed) return;
        NSString *next = ks999_nextFeedID(feed);
        if (ks999_nextClearCancel(true, next != nil, token.length > 0,
                                  [token isEqualToString:next], replaced))
            objc_setAssociatedObject(owner, &ks999_nextCancelKey, nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
    } @catch (__unused NSException *exception) {
        // 换条身份不明时保留取消状态。
    }
}

static BOOL ks999_nextOffer(id<KS999NextManagerAccess> owner, const void *requested) {
    @try {
        if (!requested || object_getClass(owner) != ks999_autoScrollNextTipsClass) return NO;
        id<KS999NextModuleAccess> module = [owner delegate];
        if (object_getClass(module) != ks999_autoScrollNextModuleClass) return NO;
        id bound = [owner feed];
        if (!ks999_nextMatches(requested, (__bridge const void *)bound,
                (__bridge const void *)[module currentFeed], (__bridge const void *)owner,
                (__bridge const void *)[module manager])) return NO;
        NSString *key = ks999_nextFeedID(bound);
        return ks999_nextCanOffer(ks999_isAutoScrollNextEnabled(), key != nil,
            ks999_nextCancelledID(owner) != nil, [module isPlay], [module isEnterBackground],
            [module inCleanScreenMode], [module checkAutoPlayEnable]);
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

/* 快手把直播和视频都放在同一份分页数据源中。只有原生常规自动播放
 * 的同步调度可以调整目的索引；手动滑动、进入直播间及其他请求不参与。 */
@protocol KS999NextSource <NSObject>
- (long long)currentIndex;
- (long long)itemsCount;
- (id)feedInfoAtIndex:(long long)index;
- (BOOL)isValidityFeedWithIndex:(long long)index;
- (BOOL)isValidityLiveFeedWithIndex:(long long)index;
@end

@protocol KS999NextController <NSObject>
- (id)currentItem;
- (id)showingItem;
- (id)viewIfLoaded;
- (void)scrollToIndex:(long long)index animated:(BOOL)animated reason:(id)reason;
- (id)dataSource;
- (id)tableView;
@end

static Class ks999_nextFeedClass, ks999_nextLiveClass;

static KS999NextKind ks999_nextReadItem(void *source, long long index) {
    id<KS999NextSource> data = (__bridge id)source;
    id feed = [data feedInfoAtIndex:index];
    if ([feed isKindOfClass:ks999_nextLiveClass])
        return [data isValidityLiveFeedWithIndex:index] ? KS999NextLive : KS999NextUnknown;
    if ([feed isKindOfClass:ks999_nextFeedClass])
        return [data isValidityFeedWithIndex:index] ? KS999NextWork : KS999NextUnknown;
    return KS999NextUnknown;
}

@protocol KS999NextLiveItemAccess <NSObject>
- (id)grootControllerContext;
- (id)feedLiveViewController;
- (id)liveFeed;
- (BOOL)isModeTypePreview;
@end

@protocol KS999NextLiveEmbedAccess <NSObject>
- (id)itemDelegate;
- (BOOL)isModeTypePreview;
- (BOOL)isDetailLive;
- (BOOL)isSmallScreenBrowsing;
- (BOOL)isContainerViewShowing;
@end

@interface KS999NextLivePreviewState : NSObject
@property (nonatomic, weak) id owner;
@property (nonatomic, weak) id item;
@property (nonatomic, weak) id feed;
@property (nonatomic, strong) dispatch_source_t timer;
@property (nonatomic, assign) unsigned remaining;
@end
@implementation KS999NextLivePreviewState
@end

static char ks999_nextLivePreviewStateKey;

static long long ks999_nextLiveDestination(id<KS999NextController> owner,
                                               id expectedItem, id expectedFeed) {
    @try {
        if (!owner || !expectedItem || !expectedFeed ||
            object_getClass(owner) != ks999_autoScrollNextControllerClass ||
            !ks999_nextLiveItemClass || [owner currentItem] != expectedItem ||
            [owner showingItem] != expectedItem ||
            ![expectedItem isKindOfClass:ks999_nextLiveItemClass] ||
            [(id<KS999NextLiveItemAccess>)expectedItem grootControllerContext] != owner ||
            [(id<KS999NextLiveItemAccess>)expectedItem liveFeed] != expectedFeed ||
            ![(id<KS999NextLiveItemAccess>)expectedItem isModeTypePreview] ||
            !ks999_isAutoScrollNextEnabled() ||
            UIApplication.sharedApplication.applicationState != UIApplicationStateActive)
            return -1;
        id<KS999NextLiveEmbedAccess> embed =
            [(id<KS999NextLiveItemAccess>)expectedItem feedLiveViewController];
        if (![embed isKindOfClass:ks999_nextEmbedClass] || ![embed isModeTypePreview] ||
            [embed isDetailLive] || [embed isSmallScreenBrowsing] ||
            ![embed isContainerViewShowing] || [embed itemDelegate] != expectedItem) return -1;
        UIView *view = [owner viewIfLoaded];
        UIScrollView *table = [owner tableView];
        if (!view.window || ![table isKindOfClass:[UIScrollView class]] || !table.window ||
            table.tracking || table.dragging || table.decelerating) return -1;
        id<KS999NextSource> data = [owner dataSource];
        Class cls = object_getClass(data);
        if (!cls ||
            !ks999_autoScrollNextHasEncoding(cls, @selector(currentIndex), NO, "q16@0:8") ||
            !ks999_autoScrollNextHasEncoding(cls, @selector(itemsCount), NO, "q16@0:8") ||
            !ks999_autoScrollNextHasEncoding(cls, @selector(feedInfoAtIndex:), NO, "@24@0:8q16") ||
            !ks999_autoScrollNextHasEncoding(cls, @selector(isValidityFeedWithIndex:), NO, "B24@0:8q16") ||
            !ks999_autoScrollNextHasEncoding(cls, @selector(isValidityLiveFeedWithIndex:), NO, "B24@0:8q16")) return -1;
        long long current = [data currentIndex], count = [data itemsCount];
        if (current < 0 || current >= count || current == LLONG_MAX || current + 1 >= count)
            return -1;
        id currentFeed = [data feedInfoAtIndex:current];
        NSString *expectedID = ks999_nextFeedID(expectedFeed);
        NSString *currentID = ks999_nextFeedID(currentFeed);
        if (![currentFeed isKindOfClass:ks999_nextLiveClass] ||
            ![data isValidityLiveFeedWithIndex:current] || !expectedID || !currentID ||
            ![expectedID isEqualToString:currentID]) return -1;
        long long next = ks999_nextLivePlaybackDestination(current, count,
            ks999_nextReadItem, (__bridge void *)data);
        if (next < 0 || ks999_nextReadItem((__bridge void *)data, next) == KS999NextUnknown)
            return -1;
        if ([owner dataSource] != data || [owner currentItem] != expectedItem ||
            [owner showingItem] != expectedItem ||
            [(id<KS999NextLiveItemAccess>)expectedItem liveFeed] != expectedFeed ||
            [data currentIndex] != current || [data itemsCount] != count ||
            !ks999_isAutoScrollNextEnabled() ||
            UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
            table.tracking || table.dragging || table.decelerating) return -1;
        return next;
    } @catch (__unused NSException *exception) {
        return -1;
    }
}

static void ks999_nextStopLivePreviewTimer(id item) {
    if (!item) return;
    KS999NextLivePreviewState *state = objc_getAssociatedObject(
        item, &ks999_nextLivePreviewStateKey);
    if (!state) return;
    dispatch_source_t timer = state.timer;
    state.timer = nil;
    state.owner = nil;
    state.item = nil;
    state.feed = nil;
    state.remaining = 0;
    objc_setAssociatedObject(item, &ks999_nextLivePreviewStateKey,
                             nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (timer) dispatch_source_cancel(timer);
}

static BOOL ks999_nextLivePreviewCurrent(KS999NextLivePreviewState *state,
                                         UIScrollView **tableOut) {
    if (tableOut) *tableOut = nil;
    if (!state || !ks999_isAutoScrollNextEnabled() || !state.item || !state.owner ||
        !state.feed || !ks999_nextLiveItemClass || !ks999_nextEmbedClass) return NO;
    id<KS999NextLiveItemAccess> item = state.item;
    id<KS999NextController> owner = state.owner;
    id<KS999NextLiveEmbedAccess> embed = [item feedLiveViewController];
    if (![item isKindOfClass:ks999_nextLiveItemClass] ||
        ![embed isKindOfClass:ks999_nextEmbedClass] ||
        [item grootControllerContext] != owner || [owner currentItem] != item ||
        [owner showingItem] != item || [item liveFeed] != state.feed ||
        ![item isModeTypePreview] || ![embed isModeTypePreview] ||
        [embed isDetailLive] || [embed isSmallScreenBrowsing] ||
        ![embed isContainerViewShowing] || [embed itemDelegate] != item) return NO;
    UIView *view = [owner viewIfLoaded];
    UIScrollView *table = [owner tableView];
    if (!view.window || ![table isKindOfClass:[UIScrollView class]] ||
        !table.window) return NO;
    if (tableOut) *tableOut = table;
    return YES;
}

static void ks999_nextStartLivePreviewTimer(id item) {
    @try {
        if (!NSThread.isMainThread || !ks999_isAutoScrollNextEnabled() ||
            !item || !ks999_nextLiveItemClass ||
            ![item isKindOfClass:ks999_nextLiveItemClass] ||
            ![(id<KS999NextLiveItemAccess>)item isModeTypePreview]) return;
        id<KS999NextLiveItemAccess> liveItem = item;
        id<KS999NextController> owner = [liveItem grootControllerContext];
        id<KS999NextLiveEmbedAccess> embed = [liveItem feedLiveViewController];
        if (!owner || ![owner isKindOfClass:ks999_autoScrollNextControllerClass] ||
            !embed || ![embed isKindOfClass:ks999_nextEmbedClass] ||
            ![embed isModeTypePreview] || [embed isDetailLive] ||
            [embed isSmallScreenBrowsing] || ![embed isContainerViewShowing] ||
            [embed itemDelegate] != liveItem || [owner currentItem] != liveItem ||
            [owner showingItem] != liveItem || ![liveItem liveFeed]) return;
        KS999NextLivePreviewState *old = objc_getAssociatedObject(
            item, &ks999_nextLivePreviewStateKey);
        if (old && old.timer && old.owner == owner && old.item == item &&
            old.feed == [liveItem liveFeed]) return;
        ks999_nextStopLivePreviewTimer(item);
        KS999NextLivePreviewState *state = [KS999NextLivePreviewState new];
        state.owner = owner;
        state.item = item;
        state.feed = [liveItem liveFeed];
        state.remaining = KS999NextLivePreviewSkipDelaySeconds;
        objc_setAssociatedObject(item, &ks999_nextLivePreviewStateKey, state,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,
                                                           0, 0, dispatch_get_main_queue());
        if (!timer) {
            ks999_nextStopLivePreviewTimer(item);
            return;
        }
        state.timer = timer;
        dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC),
                                  NSEC_PER_SEC, NSEC_PER_MSEC * 100);
        __weak KS999NextLivePreviewState *weakState = state;
        __weak id weakItem = item;
        dispatch_source_set_event_handler(timer, ^{
            KS999NextLivePreviewState *current = weakState;
            id currentItem = weakItem;
            if (!current || !current.timer || !currentItem) return;
            UIScrollView *table = nil;
            if (!ks999_nextLivePreviewCurrent(current, &table)) {
                ks999_nextStopLivePreviewTimer(currentItem);
                return;
            }
            if (table.tracking || table.dragging || table.decelerating) {
                ks999_nextStopLivePreviewTimer(currentItem);
                return;
            }
            if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive)
                return;
            current.remaining = ks999_nextLiveSkipTick(current.remaining, YES, YES);
            if (current.remaining) return;
            id<KS999NextLiveItemAccess> heldItem = current.item;
            id<KS999NextController> heldOwner = current.owner;
            id heldFeed = current.feed;
            if (!heldItem || !heldOwner || !heldFeed ||
                [heldOwner currentItem] != heldItem || [heldOwner showingItem] != heldItem ||
                [heldItem grootControllerContext] != heldOwner ||
                [heldItem liveFeed] != heldFeed || ![heldItem isModeTypePreview]) {
                ks999_nextStopLivePreviewTimer(currentItem);
                return;
            }
            long long destination = ks999_nextLiveDestination(heldOwner, heldItem, heldFeed);
            ks999_nextStopLivePreviewTimer(currentItem);
            if (destination < 0) return;
            @try {
                /* Directly page the feed to the next ordinary work. Do not call
                 * KSSLiveSlideViewItem's autoPlay path: that path can open the
                 * live room instead of keeping this feature in the feed. */
                [heldOwner scrollToIndex:destination animated:YES reason:nil];
            } @catch (__unused NSException *exception) {
                // Native feed paging remains authoritative if the target changed.
            }
        });
        dispatch_resume(timer);
    } @catch (__unused NSException *exception) {
        ks999_nextStopLivePreviewTimer(item);
    }
}

%group KS999NextLiveEntry
%hook KS999KwaiNextLiveItem
- (void)didAppearViewItem:(id)context {
    %orig(context);
    ks999_nextStartLivePreviewTimer((id)self);
}
- (void)didDisappearViewItem:(id)context {
    ks999_nextStopLivePreviewTimer((id)self);
    %orig(context);
}
- (void)containerItemDidStartPlay:(id)context {
    %orig(context);
    ks999_nextStartLivePreviewTimer((id)self);
}
- (void)prepareForReuse {
    ks999_nextStopLivePreviewTimer((id)self);
    %orig;
}
- (BOOL)isModeTypePreview {
    BOOL native = %orig;
    if (!native) ks999_nextStopLivePreviewTimer((id)self);
    return native;
}
%end

%end

static void ks999_installNextLiveIfAvailable(void) {
    if (ks999_nextLiveInstalled) return;
    Class owner = ks999_autoScrollNextControllerClass;
    Class liveItem = objc_lookUpClass("KSSLiveSlideViewItem");
    Class embed = objc_lookUpClass("KSTEmbedLiveViewController");
    ks999_nextFeedClass = objc_lookUpClass("KSFeed");
    ks999_nextLiveClass = objc_lookUpClass("KSLiveFeed");
    ks999_nextLiveItemClass = liveItem;
    ks999_nextEmbedClass = embed;
    if (!ks999_nextFeedClass || !ks999_nextLiveClass || !liveItem || !embed ||
        !ks999_autoScrollNextHasEncoding(owner, sel_registerName("scrollToIndex:animated:reason:"), NO, "v36@0:8q16B24@28") ||
        !ks999_autoScrollNextHasEncoding(owner, @selector(currentItem), NO, "@16@0:8") ||
        !ks999_autoScrollNextHasEncoding(owner, @selector(showingItem), NO, "@16@0:8") ||
        !ks999_autoScrollNextHasEncoding(owner, @selector(viewIfLoaded), NO, "@16@0:8") ||
        !ks999_autoScrollNextHasEncoding(owner, @selector(dataSource), NO, "@16@0:8") ||
        !ks999_autoScrollNextHasEncoding(owner, @selector(tableView), NO, "@16@0:8") ||
        !ks999_autoScrollNextHasEncoding(liveItem, @selector(didAppearViewItem:), NO, "v24@0:8@16") ||
        !ks999_autoScrollNextHasEncoding(liveItem, @selector(didDisappearViewItem:), NO, "v24@0:8@16") ||
        !ks999_autoScrollNextHasEncoding(liveItem, @selector(containerItemDidStartPlay:), NO, "v24@0:8@16") ||
        !ks999_autoScrollNextHasEncoding(liveItem, @selector(prepareForReuse), NO, "v16@0:8") ||
        !ks999_autoScrollNextHasEncoding(liveItem, @selector(isModeTypePreview), NO, "B16@0:8") ||
        !ks999_autoScrollNextHasEncoding(liveItem, @selector(grootControllerContext), NO, "@16@0:8") ||
        !ks999_autoScrollNextHasEncoding(liveItem, @selector(feedLiveViewController), NO, "@16@0:8") ||
        !ks999_autoScrollNextHasEncoding(liveItem, @selector(liveFeed), NO, "@16@0:8") ||
        !ks999_autoScrollNextHasEncoding(embed, @selector(itemDelegate), NO, "@16@0:8") ||
        !ks999_autoScrollNextHasEncoding(embed, @selector(isModeTypePreview), NO, "B16@0:8") ||
        !ks999_autoScrollNextHasEncoding(embed, @selector(isDetailLive), NO, "B16@0:8") ||
        !ks999_autoScrollNextHasEncoding(embed, @selector(isSmallScreenBrowsing), NO, "B16@0:8") ||
        !ks999_autoScrollNextHasEncoding(embed, @selector(isContainerViewShowing), NO, "B16@0:8")) return;
    %init(KS999NextLiveEntry, KS999KwaiNextLiveItem = liveItem);
    ks999_nextLiveInstalled = YES;
}

%group KS999AutoScrollNextEntry
%hook KS999KwaiAutoScrollNextComponentManager

- (void)loadComponents:(id)items {
    id nativeItems = items;
    KS999AutoScrollNextAssemblyBinding *binding = nil;
    KS999AutoScrollNextAssemblyContext *scope = nil;
    BOOL ownsPending = NO;
    @try {
        nativeItems = ks999_autoScrollNextPrepareComponents(self, items, &binding,
                                                            &scope, &ownsPending);
    } @catch (__unused NSException *exception) {
        ks999_autoScrollNextFinishAssembly(binding, scope, ownsPending);
        binding = nil;
        scope = nil;
        ownsPending = NO;
        nativeItems = items; // Only pre-orig preparation is fail-open.
    }
    @try {
        %orig(nativeItems); // Exactly once. Native init failures MUST propagate.
    } @finally {
        ks999_autoScrollNextFinishAssembly(binding, scope, ownsPending);
    }
}

%end

%hook KS999KwaiNextTips

- (BOOL)enableSwitchNextWithFeed:(id)feed {
    KS999NextRequest saved = ks999_nextRequest;
    ks999_nextRequest = ks999_nextBegin(ks999_isAutoScrollNextEnabled(), NSThread.isMainThread,
        (__bridge const void *)self, (__bridge const void *)feed);
    @try {
        return %orig(feed);
    } @finally {
        ks999_nextRequest = saved;
    }
}

- (BOOL)needSwitchNext {
    const void *requested = ks999_nextTake(&ks999_nextRequest, (__bridge const void *)self);
    BOOL native = %orig;
    return native || (requested && ks999_nextOffer((id)self, requested));
}

- (void)cancelAutoSwitchNext {
    ks999_nextCancel((id)self);
    %orig;
}

- (void)cancelOpenAutoPlayNext {
    ks999_nextCancel((id)self);
    %orig;
}

- (void)resetFeed:(id)feed {
    NSString *token = nil;
    BOOL replaced = NO;
    @try {
        if (NSThread.isMainThread && object_getClass(self) == ks999_autoScrollNextTipsClass) {
            token = ks999_nextCancelledID(self);
            if (token && !token.length) {
                id old = [(id<KS999NextManagerAccess>)self feed];
                replaced = old && old != feed;
            }
        }
    } @catch (__unused NSException *exception) {
        token = nil;
    }
    %orig(feed);
    if (token) ks999_nextDidReset((id)self, feed, token, replaced);
}

%end

/* This is deliberately only the native permission predicate. When our own
 * switch is ON the native normal-screen gate is granted; when OFF the exact
 * native result is returned. Subsequent eligibility and actual feed
 * navigation remain entirely in Kuaishou.
 */
%hook KS999AutoScrollNextNormalVideoPage
- (BOOL)enableAutoPlayNextInNormalScreen {
    if (ks999_isAutoScrollNextEnabled()) return YES;
    return %orig;
}
%end

%hook KS999AutoScrollNextAdVideoPage
- (BOOL)enableAutoPlayNextInNormalScreen {
    if (ks999_isAutoScrollNextEnabled()) return YES;
    return %orig;
}
%end

%hook KS999AutoScrollNextAdPredictActor
- (BOOL)enableAutoPlayNextInNormalScreen {
    if (ks999_isAutoScrollNextEnabled()) return YES;
    return %orig;
}
%end
%end

static BOOL ks999_installAutoScrollNextMethodGate(Class componentManagerClass,
                                                 Class moduleClass,
                                                 Class normalVideoClass,
                                                 Class adVideoClass,
                                                 Class adPredictActorClass) {
    if (!componentManagerClass || !moduleClass || !normalVideoClass || !adVideoClass ||
        !adPredictActorClass || !ks999_autoScrollNextTipsClass ||
        !ks999_autoScrollNextControllerClass || !ks999_autoScrollNextItemClass) return NO;
    Class tips = ks999_autoScrollNextTipsClass;
    return ks999_autoScrollNextHasEncoding(componentManagerClass,
               sel_registerName("loadComponents:"), NO, "v24@0:8@16") &&
           ks999_autoScrollNextHasEncoding(ks999_autoScrollNextItemClass,
               sel_registerName("itemWithClass:"), YES, "@24@0:8#16") &&
           ks999_autoScrollNextHasEncoding(moduleClass,
               sel_registerName("initWithComponentInitiateContext:"), NO, "@24@0:8@16") &&
           ks999_autoScrollNextHasEncoding(moduleClass, @selector(manager), NO, "@16@0:8") &&
           ks999_autoScrollNextHasEncoding(moduleClass, @selector(currentFeed), NO, "@16@0:8") &&
           ks999_autoScrollNextHasEncoding(moduleClass, @selector(isPlay), NO, "B16@0:8") &&
           ks999_autoScrollNextHasEncoding(moduleClass, @selector(isEnterBackground), NO, "B16@0:8") &&
           ks999_autoScrollNextHasEncoding(moduleClass, @selector(inCleanScreenMode), NO, "B16@0:8") &&
           ks999_autoScrollNextHasEncoding(moduleClass, @selector(checkAutoPlayEnable), NO, "B16@0:8") &&
           ks999_autoScrollNextHasEncoding(tips, @selector(delegate), NO, "@16@0:8") &&
           ks999_autoScrollNextHasEncoding(tips, @selector(feed), NO, "@16@0:8") &&
           ks999_autoScrollNextHasEncoding(tips, sel_registerName("enableSwitchNextWithFeed:"), NO, "B24@0:8@16") &&
           ks999_autoScrollNextHasEncoding(tips, sel_registerName("needSwitchNext"), NO, "B16@0:8") &&
           ks999_autoScrollNextHasEncoding(tips, sel_registerName("cancelAutoSwitchNext"), NO, "v16@0:8") &&
           ks999_autoScrollNextHasEncoding(tips, sel_registerName("cancelOpenAutoPlayNext"), NO, "v16@0:8") &&
           ks999_autoScrollNextHasEncoding(tips, sel_registerName("resetFeed:"), NO, "v24@0:8@16") &&
           ks999_autoScrollNextHasEncoding(normalVideoClass,
               sel_registerName("enableAutoPlayNextInNormalScreen"), NO, "B16@0:8") &&
           ks999_autoScrollNextHasEncoding(adVideoClass,
               sel_registerName("enableAutoPlayNextInNormalScreen"), NO, "B16@0:8") &&
           ks999_autoScrollNextHasEncoding(adPredictActorClass,
               sel_registerName("enableAutoPlayNextInNormalScreen"), NO, "B16@0:8");
}

BOOL ks999_installAutoScrollNextHooks(void) {
    static BOOL installed;
    if (installed) {
        @try {
            ks999_installNextLiveIfAvailable();
        } @catch (__unused NSException *exception) {
            // 等待直播框架镜像加载，不重复注册主组。
        }
        return YES;
    }
    @try {
        Class componentManagerClass = objc_lookUpClass("KSGRComponentManager");
        Class moduleClass = objc_lookUpClass("KSGRKwaiAutoSwitchNextModule");
        Class normalVideoClass = objc_lookUpClass("KSTabBarNewSlideFeedViewController");
        Class adVideoClass = objc_lookUpClass("KSAdTabBarFeedViewController");
        Class adPredictActorClass = objc_lookUpClass("KSAdPredictToNextActor");
        ks999_autoScrollNextControllerClass = objc_lookUpClass("KSGRKwaiController");
        ks999_autoScrollNextItemClass = objc_lookUpClass("KSGrootComponentItem");
        ks999_autoScrollNextTipsClass = objc_lookUpClass("KSGRKwaiAutoSwitchNextTipsManager");
        if (!ks999_installAutoScrollNextMethodGate(componentManagerClass, moduleClass,
                normalVideoClass, adVideoClass, adPredictActorClass)) return NO;
        ks999_autoScrollNextComponentManagerClass = componentManagerClass;
        ks999_autoScrollNextModuleClass = moduleClass;
        %init(KS999AutoScrollNextEntry,
              KS999KwaiAutoScrollNextComponentManager = componentManagerClass,
              KS999KwaiNextTips = ks999_autoScrollNextTipsClass,
              KS999AutoScrollNextNormalVideoPage = normalVideoClass,
              KS999AutoScrollNextAdVideoPage = adVideoClass,
              KS999AutoScrollNextAdPredictActor = adPredictActorClass);
        @try {
            ks999_installNextLiveIfAvailable();
        } @catch (__unused NSException *exception) {
            // 可选落点接口异常也完成主组注册，不会重复装配。
        }
        installed = YES;
        return YES;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

BOOL ks999_autoScrollNextLiveHooksReady(void) {
    return ks999_nextLiveInstalled;
}
