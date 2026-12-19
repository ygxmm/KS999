#import "KS999SpeedTipBackground.h"
#import "KS999Config.h"
#import "KS999FollowDetail.h"
#import "KS999SpeedTipPolicy.h"
#import <objc/runtime.h>
#import <string.h>

@interface KS999SpeedTipBinding : NSObject
@property (nonatomic, weak) UIViewController *owner;
@property (nonatomic, weak) KS999KwaiSlideBrowse *page;
@property (nonatomic, weak) KS999KwaiFeaturedDetail *detail;
@property (nonatomic, weak) UIScrollView *table;
@property (nonatomic, weak) KS999KwaiFeaturedCell *cell;
@property (nonatomic, weak) id item;
@property (nonatomic, weak) UIView *host;
@property (nonatomic, weak) KS999KwaiPhotoComponent *photo;
@property (nonatomic, weak) id model;
@property (nonatomic, weak) KS999KwaiVideoFeed *feed;
@property (nonatomic, weak) UIView *media;
@property (nonatomic, weak) UIWindow *window;
@property (nonatomic, weak) id config;
@end
@implementation KS999SpeedTipBinding
@end

@interface KS999SpeedTipState : NSObject
@property (nonatomic, strong) KS999SpeedTipBinding *binding;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic, strong) UIColor *nativeColor;
@property (nonatomic) BOOL hasNativeColor;
@property (nonatomic) BOOL ownsClear;
@property (nonatomic) BOOL applying;
@property (nonatomic) BOOL restoring;
@property (nonatomic) NSUInteger showingDepth;
@property (nonatomic) BOOL showFailed;
@property (nonatomic) BOOL pendingRedirect;
@property (nonatomic) BOOL yielded;
@end
@implementation KS999SpeedTipState
@end

static NSMapTable<UIView *, KS999SpeedTipState *> *ks999_speedTipStates;
static NSMapTable<UIView *, KS999SpeedTipState *> *ks999_speedTipMap(void) {
    if (!ks999_speedTipStates) ks999_speedTipStates = [NSMapTable weakToStrongObjectsMapTable];
    return ks999_speedTipStates;
}
static Class ks999_speedTipClass(const char *name) { return objc_lookUpClass(name); }
static BOOL ks999_speedTipIsClass(id value, const char *name) {
    Class cls = ks999_speedTipClass(name);
    return value && cls && [value isKindOfClass:cls];
}
static BOOL ks999_speedTipVisible(UIView *view, UIWindow *window) {
    if (!view || !window || view.window != window) return NO;
    for (UIView *v = view; v; v = v.superview) {
        if (v.hidden || v.alpha <= .01) return NO;
        if (v == window) return YES;
    }
    return NO;
}
static id ks999_speedTipPhotoTip(KS999KwaiPhotoComponent *photo) {
    if (!photo) return nil;
    Ivar ivar = class_getInstanceVariable(object_getClass(photo), "_pressControlSpeedTipView");
    return ivar ? object_getIvar(photo, ivar) : nil;
}
static BOOL ks999_speedTipColorIsClear(UIColor *color) {
    return color == UIColor.clearColor || [color isEqual:UIColor.clearColor];
}

static BOOL ks999_speedTipSceneEligible(KS999KwaiFeaturedDetail *detail, BOOL maintainingLease) {
    KS999SpeedTipSceneFacts facts = {0};
    facts.cleanScreen = detail.isInZoomInCleanScreenMode;
    facts.updating = detail.updatingContentLayout;
    facts.videoZoom = [detail isVideoZoomingModeUsed];
    facts.commentZoom = [(KS999KwaiFollowDetail *)detail isInCommentVideoZoomingMode];
    facts.maintainingLease = maintainingLease;
    if (facts.cleanScreen) {
        Method method = class_getInstanceMethod(object_getClass(detail), @selector(kmpIsBeginLongPressSpeed));
        facts.speedGetterAvailable = method && method_getNumberOfArguments(method) == 2 &&
            !strcmp(method_getTypeEncoding(method), "B16@0:8");
        if (facts.speedGetterAvailable) facts.longPressSpeed = [detail kmpIsBeginLongPressSpeed];
    }
    return KS999SpeedTipSceneEligible(facts);
}

// Home opens some feeds as the top controller of a navigation stack (10129).
// An existing Cube stays authoritative even when its selection is changing.
static UIViewController *ks999_speedTipOwner(KS999KwaiSlideBrowse *page) {
    KS999KwaiCubeRoot *root = nil;
    for (UIViewController *p = page.parentViewController; p; p = p.parentViewController) {
        if (ks999_speedTipIsClass(p, "KSCubeRootViewController")) { root = (id)p; break; }
    }
    if (root) {
        if (root.selectedVC != page) return nil;
        return root;
    }
    UINavigationController *nav = page.navigationController;
    if (!nav || !KS999SpeedTipNavigationSelected(page.parentViewController == nav,
            nav.topViewController == page, nav.visibleViewController == page,
            nav.presentedViewController != nil || page.presentedViewController != nil)) return nil;
    return nav;
}

// Resolve only the show-call host's exact, currently-selected ordinary-video card.
static KS999SpeedTipBinding *ks999_speedTipResolve(UIView *host, BOOL requireScene) {
    if (!NSThread.isMainThread || !ks999_speedTipIsClass(host, "KSSlideEventInterceptView")) return nil;
    KS999KwaiFeaturedDetail *detail = (id)host.nextResponder;
    if (!ks999_speedTipIsClass(detail, "KSTabBarNewSlideFeedViewController") ||
        detail.viewIfLoaded != host || (requireScene &&
            (!ks999_speedTipSceneEligible(detail, NO) || detail.presentedViewController))) return nil;
    KS999KwaiSlideBrowse *page = (id)detail.parentViewController;
    if (!ks999_speedTipIsClass(page, "KSGRTabBarBrowseViewController") ||
        !page.tableView || detail.layoutConfig != page.layoutConfig) return nil;
    UIViewController *owner = ks999_speedTipOwner(page);
    UIView *rootView = owner.viewIfLoaded, *pageView = page.viewIfLoaded;
    UIWindow *window = pageView.window;
    if (!owner || !rootView || !window || rootView.window != window ||
        ![pageView isDescendantOfView:rootView] || !ks999_speedTipVisible(pageView, window) ||
        !ks999_speedTipVisible(host, window) || host.superview == nil) return nil;

    UIScrollView *table = page.tableView;
    if (!ks999_speedTipIsClass(table, "KSGRBrowseTableView") || table.window != window ||
        ![table isDescendantOfView:pageView] || ![table respondsToSelector:@selector(currentIndex)] ||
        ![table respondsToSelector:@selector(cellsOnTableView)]) return nil;
    KS999KwaiFeaturedTable *pager = (id)table;
    NSArray *cells = [table cellsOnTableView];
    if (![cells isKindOfClass:NSArray.class]) return nil;
    KS999KwaiFeaturedCell *cell = nil;
    NSUInteger currentMatches = 0;
    for (id candidate in cells) {
        if (!ks999_speedTipIsClass(candidate, "KSTBrowseTableViewCell") ||
            [candidate superview] != table || [(KS999KwaiFeaturedCell *)candidate index] != pager.currentIndex) continue;
        currentMatches++;
        cell = candidate;
    }
    id item = cell.grootViewItem;
    if (currentMatches != 1 || host.superview != cell ||
        !ks999_speedTipIsClass(item, "KSGRTabBarFeedDetailViewItem") ||
        [item viewController] != detail || [item layoutConfig] != page.layoutConfig ||
        detail.layoutConfig != page.layoutConfig || cell.window != window) return nil;

    KS999KwaiPhotoComponent *photo = detail.photoComponent;
    id model = detail.viewModel;
    KS999KwaiVideoFeed *feed = photo.feed;
    UIView *media = [photo view];
    if (!ks999_speedTipIsClass(photo, "KSTabBarFeedPhotoComponent") ||
        !ks999_speedTipIsClass(model, "KSFeedViewModel") || !ks999_speedTipIsClass(feed, "KSFeed") ||
        photo.feedDetailViewController != detail || [photo viewModel] != model ||
        [model feed] != feed || !feed.isVideo || feed.isPanoramicVideo || [feed kIsAd] ||
        [photo useDuoContentLayout] || [photo useAdPhotoLayout] || [photo useProfileStateLayout] ||
        !media || media.superview != host || media.window != window) return nil;

    KS999SpeedTipBinding *b = [KS999SpeedTipBinding new];
    b.owner = owner; b.page = page; b.detail = detail; b.table = table; b.cell = cell;
    b.item = item; b.host = host; b.photo = photo; b.model = model; b.feed = feed;
    b.media = media; b.window = window; b.config = page.layoutConfig;
    return b;
}
static BOOL ks999_speedTipSameBinding(KS999SpeedTipBinding *a, KS999SpeedTipBinding *b) {
    return a && b && a.owner && a.owner == b.owner && a.page == b.page && a.detail == b.detail &&
        a.table == b.table && a.cell == b.cell && a.item == b.item && a.host == b.host &&
        a.photo == b.photo && a.model == b.model && a.feed == b.feed && a.media == b.media &&
        a.window == b.window && a.config == b.config;
}
static BOOL ks999_speedTipPhysicalMatch(UIView *tip, KS999SpeedTipState *state, BOOL inShow) {
    UIView *host = state.binding.host;
    if (!tip || object_getClass(tip) != ks999_speedTipClass("KSTabbarPhotoPressControlSpeedTipView") ||
        !host || (tip.window && tip.window != state.binding.window)) return NO;
    if (!inShow && ks999_speedTipPhotoTip(state.binding.photo) != tip &&
        (!tip.superview || ![tip isDescendantOfView:host])) return NO;
    if (tip.superview) {
        if (![tip isDescendantOfView:host] || (state.parent && tip.superview != state.parent)) return NO;
    } else if (!inShow) {
        return NO;
    }
    return YES;
}
static BOOL ks999_speedTipCurrentOwner(UIView *tip, KS999SpeedTipState *state) {
    if (!state.binding || state.yielded || !ks999_isBottomBarTransparentEnabled() ||
        !ks999_speedTipPhysicalMatch(tip, state, state.showingDepth != 0)) return NO;
    KS999SpeedTipBinding *current = ks999_speedTipResolve(state.binding.host, NO);
    return ks999_speedTipSameBinding(state.binding, current) &&
        !current.detail.presentedViewController &&
        ks999_speedTipSceneEligible(current.detail, state.ownsClear);
}
static BOOL ks999_speedTipSamePhysicalOwner(UIView *tip, KS999SpeedTipState *state) {
    if (!state.binding) return NO;
    KS999SpeedTipBinding *current = ks999_speedTipResolve(state.binding.host, NO);
    if (!ks999_speedTipSameBinding(state.binding, current)) return NO;
    // Detached original tips may be returned after native removal. Current
    // logical binding is still mandatory: a reused host cannot borrow old color.
    BOOL inOriginalHost = tip.superview && [tip isDescendantOfView:state.binding.host];
    if (tip.superview && state.parent && tip.superview != state.parent) return NO;
    if (tip.superview && !inOriginalHost) return NO;
    if (tip.window && tip.window != state.binding.window) return NO;
    return YES;
}
static void ks999_speedTipForget(UIView *tip) {
    [ks999_speedTipStates removeObjectForKey:tip];
}
static void ks999_speedTipYield(KS999SpeedTipState *state) {
    // Keep a weak-key tombstone: a later show is not new authority to seize the
    // same foreign/rebound tip and relabel its current value as a baseline.
    state.yielded = YES;
    state.ownsClear = NO;
    state.pendingRedirect = NO;
}

static BOOL ks999_speedTipRestore(UIView *tip, KS999SpeedTipState *state) {
    BOOL samePhysical = ks999_speedTipSamePhysicalOwner(tip, state);
    BOOL currentClear = ks999_speedTipColorIsClear(tip.backgroundColor);
    if (!KS999SpeedTipMayRestore(state.ownsClear, currentClear, state.hasNativeColor, samePhysical)) {
        if (state.ownsClear) ks999_speedTipYield(state);
        return NO;
    }
    state.restoring = YES;
    @try { tip.backgroundColor = state.nativeColor; }
    @finally { state.restoring = NO; }
    BOOL restored = [tip.backgroundColor isEqual:state.nativeColor] ||
        (tip.backgroundColor == nil && state.nativeColor == nil);
    if (restored) {
        state.ownsClear = NO;
        ks999_speedTipForget(tip);
    }
    return restored; // Failed return retains the same physical lease for retry.
}

BOOL ks999_speedTipBeginShow(UIView *tip, UIView *host) {
    if (!NSThread.isMainThread || !ks999_isBottomBarTransparentEnabled() ||
        object_getClass(tip) != ks999_speedTipClass("KSTabbarPhotoPressControlSpeedTipView")) return NO;
    KS999SpeedTipBinding *binding = ks999_speedTipResolve(host, YES);
    if (!binding || (tip.superview && ![tip isDescendantOfView:host]) ||
        (tip.window && tip.window != binding.window)) return NO;
    NSMapTable *map = ks999_speedTipMap();
    KS999SpeedTipState *state = [map objectForKey:tip];
    KS999SpeedTipBinding *old = state.binding;
    BOOL samePhysical = !state || ((!state.parent || !tip.superview || state.parent == tip.superview) &&
        (!tip.window || tip.window == state.binding.window));
    if (!KS999SpeedTipMayBeginShow(state != nil, !state || ks999_speedTipSameBinding(old, binding),
            samePhysical, state.yielded, state.ownsClear, ks999_speedTipColorIsClear(tip.backgroundColor))) {
        ks999_speedTipYield(state);
        return NO;
    }
    if (!state) {
        state = [KS999SpeedTipState new];
        state.binding = binding;
        state.parent = tip.superview;
        state.nativeColor = tip.backgroundColor;
        state.hasNativeColor = YES; // nil is a valid native value.
        [map setObject:state forKey:tip];
    }
    if (!state.showingDepth) state.showFailed = NO;
    state.showingDepth++;
    return YES;
}

BOOL ks999_speedTipPrepareNativeBackground(UIView *tip, UIColor *requested, UIColor **replacement) {
    if (!NSThread.isMainThread || !replacement) return NO;
    KS999SpeedTipState *state = [ks999_speedTipStates objectForKey:tip];
    if (!state || state.yielded || state.applying || state.restoring || state.pendingRedirect) return NO;
    BOOL currentClear = ks999_speedTipColorIsClear(tip.backgroundColor);
    KS999SpeedTipWriteFacts facts = {
        .enabled = ks999_isBottomBarTransparentEnabled(),
        .ownerCurrent = ks999_speedTipCurrentOwner(tip, state),
        .physicalBinding = ks999_speedTipPhysicalMatch(tip, state, state.showingDepth != 0),
        .restoring = state.restoring || state.applying,
        .alreadyApplied = state.ownsClear,
        .currentIsClear = currentClear,
    };
    if (!KS999SpeedTipMayRedirect(facts)) {
        if (state.ownsClear && !currentClear) ks999_speedTipYield(state);
        return NO;
    }
    state.nativeColor = requested;
    state.hasNativeColor = YES;
    state.pendingRedirect = YES;
    state.ownsClear = YES; // Possible write is tracked even if native throws after mutation.
    *replacement = UIColor.clearColor;
    return YES;
}

void ks999_speedTipDidRedirectNativeBackground(UIView *tip) {
    KS999SpeedTipState *state = [ks999_speedTipStates objectForKey:tip];
    if (!state || !state.pendingRedirect) return;
    state.pendingRedirect = NO;
    if (ks999_speedTipColorIsClear(tip.backgroundColor)) state.ownsClear = YES;
    else ks999_speedTipYield(state);
}

static void ks999_speedTipApplyClear(UIView *tip, KS999SpeedTipState *state) {
    if (ks999_speedTipColorIsClear(tip.backgroundColor)) return; // Native clear needs no restoration lease.
    state.applying = YES;
    state.ownsClear = YES; // Track an uncertain setter before invoking native code.
    @try { tip.backgroundColor = UIColor.clearColor; }
    @finally {
        state.applying = NO;
        // A setter may throw after mutation. Preserve the actual clear lease
        // rather than losing the only safe return path on an exception.
        state.ownsClear = ks999_speedTipColorIsClear(tip.backgroundColor);
        if (!state.ownsClear) ks999_speedTipYield(state);
    }
}

void ks999_speedTipFinishShow(UIView *tip, UIView *host, BOOL began, BOOL nativeCompleted) {
    if (!began || !NSThread.isMainThread) return;
    KS999SpeedTipState *state = [ks999_speedTipStates objectForKey:tip];
    if (!state || !state.showingDepth) return;
    if (!nativeCompleted) state.showFailed = YES;
    state.showingDepth--;
    if (state.showingDepth) return; // Only the outer native return settles the show.
    if (state.showFailed || state.yielded || !ks999_isBottomBarTransparentEnabled()) {
        if (state.ownsClear) ks999_speedTipRestore(tip, state);
        else if (!state.yielded) ks999_speedTipForget(tip);
        return;
    }
    if (!ks999_speedTipCurrentOwner(tip, state) || state.binding.host != host ||
        ![tip isDescendantOfView:host] || (state.parent && tip.superview != state.parent)) {
        ks999_speedTipYield(state);
        return;
    }
    state.parent = tip.superview;
    if (state.ownsClear && !ks999_speedTipColorIsClear(tip.backgroundColor)) {
        ks999_speedTipYield(state);
        return;
    }
    ks999_speedTipApplyClear(tip, state); // Synchronous, same-show boundary; no text/layout writes.
}

void ks999_speedTipDidMoveToWindow(UIView *tip) {
    if (!NSThread.isMainThread) return;
    KS999SpeedTipState *state = [ks999_speedTipStates objectForKey:tip];
    if (!state || state.yielded || state.showingDepth || state.restoring) return;
    if ((tip.superview && state.parent && tip.superview != state.parent) ||
        (tip.window && tip.window != state.binding.window)) {
        ks999_speedTipYield(state); // Migration is not permission to write the old color.
        return;
    }
    if (!tip.window && state.ownsClear) ks999_speedTipRestore(tip, state);
}

void ks999_refreshSpeedTipBackgrounds(void) {
    if (!NSThread.isMainThread) return;
    NSMapTable *map = ks999_speedTipStates;
    for (UIView *tip in map.keyEnumerator.allObjects) {
        @try {
            KS999SpeedTipState *state = [map objectForKey:tip];
            if (!state || state.yielded || state.showingDepth || state.restoring) continue;
            BOOL currentClear = ks999_speedTipColorIsClear(tip.backgroundColor);
            if (!currentClear && state.ownsClear) {
                ks999_speedTipYield(state); // Foreign writer already owns the visible value.
                continue;
            }
            if (!ks999_speedTipSamePhysicalOwner(tip, state)) {
                ks999_speedTipYield(state);
                continue;
            }
            if (ks999_isBottomBarTransparentEnabled()) {
                if (!tip.window && state.ownsClear) ks999_speedTipRestore(tip, state);
                continue; // Refresh never reacquires or reapplies a foreign color.
            }
            if (state.ownsClear && currentClear) ks999_speedTipRestore(tip, state);
            else ks999_speedTipForget(tip);
        } @catch (__unused NSException *exception) {
            // A failed optional return must not block the legacy full-screen
            // refresh chain. Retain any uncertain lease; do not force a color.
        }
    }
}
