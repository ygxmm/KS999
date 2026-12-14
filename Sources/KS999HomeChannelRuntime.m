#import "KS999HomeChannelRuntime.h"
#import "KS999HomeChannelButtons.h"
#import "KS999HomeChannelPreferences.h"
#import "KS999HomeChannelDirectory.h"
#import "KS999HomeChannelPolicy.h"
#import "KS999HomeChannelCenter.h"
#import "KS999HomeChannelSort.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <substrate.h>
#include <math.h>
#include <string.h>

// A separate, weakly indexed state for each verified home and configuration.
// Layout and switch notifications carry an owner. Never search for one.
@interface KS999HCRState : NSObject
@property(nonatomic, weak) UIViewController *box;
@property(nonatomic, weak) UIViewController *root;
@property(nonatomic, weak) UIView *top;
@property(nonatomic, weak) id config;
@property(nonatomic, copy) NSArray *full;       // shallow; original children only
@property(nonatomic, copy) NSArray *stamps;     // immutable IDs/subIDs, never VCs
@property(nonatomic, copy) NSArray *applied;    // native readback, not a pending plan
@property(nonatomic, copy) NSArray *projection; // scoped to the current native call
@property(nonatomic, readonly) BOOL processing;
@property(nonatomic) NSUInteger revision, ownDepth, updateDepth, nativeDepth;
@property(nonatomic) BOOL lost, pending, enteringOwn, protectionFailed;
@end
@implementation KS999HCRState
- (BOOL)processing { return self.projection != nil; }
@end

static NSMapTable<UIViewController *, KS999HCRState *> *RStates;
static NSMapTable<id, KS999HCRState *> *RByConfig;
static NSHashTable *RManagedConfigs;
static __weak UIViewController *RRoot;
static __weak UIViewController *RCurrentBox;
static __weak UIView *RCurrentTop;
static __weak UIWindow *RRootWindow;
static CGSize RLastSize;
static BOOL RRefreshQueued;
static BOOL RWasHomeSelected;
static NSHashTable *RRetiredConfigs; // weak tombstones: late callbacks never rebind
static void (*ROrigSet)(id, SEL, id);
static void (*ROrigUpdate)(id, SEL, id);
static NSUInteger RUpdateDepth;
static BOOL RInstalled;
static id RObserver;
static void RRefreshState(KS999HCRState *state);
static void RSyncPresentation(KS999HCRState *s);
static void RSchedule(UIViewController *box);

static BOOL RABI(id object, SEL selector, const char *types) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), selector) : NULL;
    return method && strcmp(method_getTypeEncoding(method), types) == 0;
}
static BOOL RClassABI(Class cls, SEL selector, const char *types) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    return method && strcmp(method_getTypeEncoding(method), types) == 0;
}
static id RGet(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    return RABI(object, selector, "@16@0:8") ? ((id (*)(id, SEL))objc_msgSend)(object, selector) : nil;
}
static BOOL RNumber(id object, NSString *name, long long *value) {
    SEL selector = NSSelectorFromString(name);
    if (!RABI(object, selector, "q16@0:8")) return NO;
    *value = ((long long (*)(id, SEL))objc_msgSend)(object, selector);
    return YES;
}
static BOOL RExact(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return object && cls && object_getClass(object) == cls;
}
static BOOL RKind(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return object && cls && [object isKindOfClass:cls];
}
static BOOL RSame(id a, id b) {
    if (![a isKindOfClass:NSArray.class] || ![b isKindOfClass:NSArray.class] || [a count] != [b count]) return NO;
    for (NSUInteger i = 0; i < [a count]; i++) if (a[i] != b[i]) return NO;
    return YES;
}
static BOOL RUnder(UIView *view, UIView *parent) {
    return parent && [view isDescendantOfView:parent];
}
static BOOL RVisible(UIView *view) {
    UIWindow *w = view.window;
    return w && !w.hidden && w.alpha > 0.01 && !view.hidden && view.alpha > 0.01;
}
static BOOL RRole(UIViewController *box, id config, UIViewController **rootOut, UIView **topOut) {
    UIViewController *root = box.parentViewController;
    long long page = 0, rootPage = 0, configPage = 0;
    if (!RExact(box, @"KSCubeBoxViewController") || !RExact(root, @"KSCubeRootViewController") ||
        !RNumber(box, @"cubePageId", &page) || page != 1 ||
        !RNumber(root, @"cubePageId", &rootPage) || rootPage != 200 ||
        !RKind(config, @"KSCubeBoxPageConfig") || !RNumber(config, @"cubePageId", &configPage) || configPage != 1 ||
        RGet(box, @"cubePageConfig") != config || RGet(box, @"cubeBoxPageConfig") != config) return NO;
    id rootConfig = RGet(root, @"cubePageConfig"), rootBoxConfig = RGet(root, @"cubeBoxPageConfig");
    if (!rootConfig || rootConfig != rootBoxConfig ||
        !RABI(config, NSSelectorFromString(@"parent"), "@16@0:8") || RGet(config, @"parent") != rootConfig) return NO;
    UIView *top = RGet(box, @"boxBarView");
    if (!box.viewIfLoaded || !root.viewIfLoaded || !RExact(top, @"KSCubeRFTopBarView") ||
        ![top isKindOfClass:UIView.class] || top.superview != box.viewIfLoaded || RGet(top, @"boxVC") != box) return NO;
    UIWindow *window = box.viewIfLoaded.window ?: root.viewIfLoaded.window ?: top.window;
    if ((box.viewIfLoaded.window && box.viewIfLoaded.window != window) ||
        (root.viewIfLoaded.window && root.viewIfLoaded.window != window) || (top.window && top.window != window)) return NO;
    if (rootOut) *rootOut = root;
    if (topOut) *topOut = top;
    return YES; // Read eligibility deliberately permits loaded/offscreen owners.
}
static BOOL RBinding(KS999HCRState *s) {
    UIViewController *root = nil; UIView *top = nil;
    return s.box && s.config && RRole(s.box, s.config, &root, &top) && root == s.root && top == s.top;
}
static BOOL RLease(KS999HCRState *s) {
    return !s.lost && RBinding(s) && !s.lost;
}
static BOOL RScrollIdle(id value, UIView *owner) {
    if (![value isKindOfClass:UIScrollView.class]) return NO;
    UIScrollView *scroll = value;
    UIPanGestureRecognizer *pan = scroll.panGestureRecognizer;
    UIGestureRecognizerState phase = pan.state;
    return RUnder(scroll, owner) && pan.view == scroll && pan.delegate == (id)scroll &&
        !scroll.tracking && !scroll.dragging && !scroll.decelerating &&
        phase != UIGestureRecognizerStateBegan && phase != UIGestureRecognizerStateChanged;
}
static BOOL RIdle(KS999HCRState *s) {
    // Getter ABI is checked on the live config; do NOT inspect private block
    // capture memory. A nil callback cannot drive the proven native chain.
    SEL callback = NSSelectorFromString(@"updateChildrenConfigBlock");
    if (!RABI(s.config, callback, "@?16@0:8") ||
        !((id (*)(id, SEL))objc_msgSend)(s.config, callback)) return NO;
    UIWindow *window = s.box.viewIfLoaded.window;
    if (!RLease(s) || RGet(s.root, @"selectedVC") != s.box || !window || !RVisible(s.root.viewIfLoaded) ||
        s.root.viewIfLoaded.window != window || s.top.window != window ||
        !RVisible(s.box.viewIfLoaded) || !RVisible(s.top) || s.box.isBeingDismissed || s.root.isBeingDismissed ||
        s.box.transitionCoordinator || s.root.transitionCoordinator) return NO;
    if (@available(iOS 13.0, *)) {
        if (window.windowScene.activationState != UISceneActivationStateForegroundActive) return NO;
    }
    id content = RGet(s.box, @"contentScrollView"), titles = RGet(s.top, @"scrollView");
    id rootScroll = RGet(s.root, @"contentScrollView");
    return content != titles && content != rootScroll && titles != rootScroll &&
        RScrollIdle(content, s.box.viewIfLoaded) && RScrollIdle(titles, s.top) &&
        RScrollIdle(rootScroll, s.root.viewIfLoaded);
}

// Presence of a private getter with an unrecognised ABI is failure, not nil.
static NSArray *RStamps(NSArray *children, id config) {
    if (![children isKindOfClass:NSArray.class] || children.count < 1 || children.count > 32) return nil;
    NSMutableArray *out = [NSMutableArray array]; NSMutableSet *ids = [NSMutableSet set];
    NSHashTable *objects = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (id child in children) {
        long long page = 0;
        SEL parentSel = NSSelectorFromString(@"parent"), subSel = NSSelectorFromString(@"cubePageSubId");
        if (!RKind(child, @"KSCubeAtomicPageConfig") || [objects containsObject:child] ||
            !RABI(child, parentSel, "@16@0:8") || !RNumber(child, @"cubePageId", &page)) return nil;
        id parent = RGet(child, @"parent"); if (parent && parent != config) return nil;
        NSString *identifier = [NSString stringWithFormat:@"%lld", page];
        if ([ids containsObject:identifier]) return nil;
        id sub = nil;
        if (class_getInstanceMethod(object_getClass(child), subSel)) {
            if (!RABI(child, subSel, "@16@0:8")) return nil;
            sub = RGet(child, @"cubePageSubId");
            if (sub && ![sub isKindOfClass:NSString.class]) return nil;
        }
        id bar = RGet(child, @"barConfig"), title = RGet(bar, @"title");
        if (!RKind(bar, @"KSCubeBarItemConfig") || ![title isKindOfClass:NSString.class] ||
            ![[title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] length]) return nil;
        [ids addObject:identifier]; [objects addObject:child];
        [out addObject:@{@"id": identifier, @"sub": sub ? [[NSString alloc] initWithString:sub] : NSNull.null}];
    }
    return [out copy];
}
static BOOL RFullValid(KS999HCRState *s) {
    NSArray *now = RStamps(s.full, s.config);
    return now && [now isEqualToArray:s.stamps];
}
static BOOL RMatches(KS999HCRState *s, NSArray *children, long long *selectedOut) {
    if (!RStamps(children, s.config) || !RSame(children, RGet(s.config, @"childrenConfig"))) return NO;
    NSArray *items = RGet(s.top, @"viewItems");
    long long index = -1, topIndex = -1, configIndex = -1, selectedPage = 0;
    UIViewController *selected = RGet(s.box, @"selectedVC");
    if (![items isKindOfClass:NSArray.class] || items.count != children.count ||
        !RNumber(s.box, @"selectedIndex", &index) || !RNumber(s.top, @"selectedIndex", &topIndex) ||
        !RNumber(s.config, @"selectedIndex", &configIndex) || index < 0 || (NSUInteger)index >= items.count ||
        index != topIndex || index != configIndex || ![selected isKindOfClass:UIViewController.class] ||
        selected.parentViewController != s.box ||
        !RNumber(selected, @"cubePageId", &selectedPage)) return NO;
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (NSUInteger i = 0; i < children.count; i++) {
        id child = children[i], item = items[i]; long long a = 0, b = 0;
        if (RGet(child, @"parent") != s.config || !RExact(item, @"KSCubeHomeTopBarItemButton") ||
            ![item isKindOfClass:UIView.class] || !RUnder(item, s.top) || [seen containsObject:item] ||
            !RNumber(child, @"cubePageId", &a) || !RNumber(item, @"cubePageId", &b) || a != b) return NO;
        [seen addObject:item];
        if (i == (NSUInteger)index && a != selectedPage) return NO;
    }
    if (selectedOut) *selectedOut = selectedPage;
    return YES;
}
static BOOL RCoherent(KS999HCRState *s, NSArray *children, long long *selectedOut) {
    return RLease(s) && RMatches(s, children, selectedOut) && !s.lost;
}

// Compare protected roles by semantics and true screen coordinates, not pointer.
// Native is allowed to replace equivalent menu/search button instances.
static NSArray *RButtons(UIView *top, NSArray *raw, NSArray *items, NSMutableSet *seen) {
    NSMutableArray *result = [NSMutableArray array];
    UIWindow *window = top.window; if (!window) return nil;
    for (id value in raw) {
        if (![value isKindOfClass:UIView.class] || !RUnder(value, top)) return nil;
        UIView *view = value;
        NSValue *pointer = [NSValue valueWithNonretainedObject:view];
        if ([seen containsObject:pointer]) return nil;
        for (id item in items) if (item == view) return nil;
        [seen addObject:pointer];
        CGRect rect = [view convertRect:view.bounds toView:window];
        rect = [window convertRect:rect toCoordinateSpace:window.screen.coordinateSpace];
        if (!isfinite(rect.origin.x) || !isfinite(rect.origin.y) || !isfinite(rect.size.width) || !isfinite(rect.size.height)) return nil;
        BOOL hidden = NO; CGFloat alpha = 1.0;
        // Only compare the bound control and its known presentation surfaces.
        UIView *container = view.superview;
        hidden = view.hidden || container.hidden || top.hidden || window.hidden;
        alpha = view.alpha * top.alpha * window.alpha * (container == top ? 1 : container.alpha);
        [result addObject:@{@"class": NSStringFromClass(object_getClass(view)),
                            @"hidden": @(view.hidden), @"alpha": @(view.alpha),
                            @"effectiveHidden": @(hidden), @"effectiveAlpha": @(alpha),
                            @"rect": [NSValue valueWithCGRect:rect]}];
    }
    return [result copy];
}
static NSDictionary *RProtection(KS999HCRState *s) {
    if (!RLease(s) || !s.top.window) return nil;
    id cfg = RGet(s.root, @"cubePageConfig");
    if (!cfg || cfg != RGet(s.root, @"cubeBoxPageConfig")) return nil;
    UIViewController *selectedBox = RGet(s.root, @"selectedVC");
    if (selectedBox != s.box || selectedBox.parentViewController != s.root) return nil;
    UIView *top = s.top;
    NSArray *items = RGet(top, @"viewItems"), *rawLeft = RGet(top, @"leftButtons");
    NSArray *peers = ks999_homeChannelProtectedRight(top, RGet(top, @"editBtn"), items,
                                                      rawLeft, RGet(top, @"rightButtons"));
    if (!peers) return nil;
    NSMutableSet *seen = [NSMutableSet set];
    NSArray *left = RButtons(top, rawLeft, items, seen), *right = RButtons(top, peers, items, seen);
    if (!left || !right) return nil;
    return @{@"window": s.top.window, @"rootConfig": cfg,
             @"selectedBox": selectedBox, @"left": left, @"right": right};
}
static BOOL RButtonMatch(NSArray *a, NSArray *b) {
    if (a.count != b.count) return NO;
    for (NSUInteger i = 0; i < a.count; i++) {
        NSDictionary *x = a[i], *y = b[i];
        for (NSString *key in @[@"class", @"hidden", @"effectiveHidden"])
            if (![x[key] isEqual:y[key]]) return NO;
        if (fabs([x[@"alpha"] doubleValue] - [y[@"alpha"] doubleValue]) > 0.001 ||
            fabs([x[@"effectiveAlpha"] doubleValue] - [y[@"effectiveAlpha"] doubleValue]) > 0.001) return NO;
        CGRect p = [x[@"rect"] CGRectValue], q = [y[@"rect"] CGRectValue];
        // A quarter physical pixel tolerates conversion roundoff, not movement.
        CGFloat epsilon = 0.25 / MAX(UIScreen.mainScreen.scale, 1.0);
        if (fabs(p.origin.x-q.origin.x) > epsilon || fabs(p.origin.y-q.origin.y) > epsilon ||
            fabs(p.size.width-q.size.width) > epsilon || fabs(p.size.height-q.size.height) > epsilon) return NO;
    }
    return YES;
}
static BOOL RProtected(KS999HCRState *s, NSDictionary *before) {
    NSDictionary *after = RProtection(s); // Compare to PRE-write baseline only.
    return before && after && before[@"window"] == after[@"window"] &&
        before[@"rootConfig"] == after[@"rootConfig"] && before[@"selectedBox"] == after[@"selectedBox"] &&
        RButtonMatch(before[@"left"], after[@"left"]) && RButtonMatch(before[@"right"], after[@"right"]);
}
static void RLose(KS999HCRState *s) {
    if (s) ks999_invalidateHomeChannelCatalog();
    s.lost = YES; s.pending = NO; ++s.revision;
}
static NSArray *RPlan(KS999HCRState *s, long long current) {
    if (!RFullValid(s)) return nil;
    long long ids[32]; bool hidden[32]; size_t indices[32], count = 0;
    NSSet *preferences = ks999_hiddenHomeChannelIDs(); // Never Prefs.catalog.
    for (NSUInteger i = 0; i < s.full.count; i++) {
        if (!RNumber(s.full[i], @"cubePageId", &ids[i])) return nil;
        hidden[i] = [preferences containsObject:s.stamps[i][@"id"]];
    }
    if (!ks999_homeChannelPlan(ids, hidden, s.full.count, current, indices, 32, &count)) return nil;
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:count];
    for (size_t i = 0; i < count; i++) [out addObject:s.full[indices[i]]];
    return [out copy];
}
static BOOL RContainsPage(NSArray *children, long long page) {
    for (id child in children) { long long n = 0; if (RNumber(child, @"cubePageId", &n) && n == page) return YES; }
    return NO;
}
static void RPut(KS999HCRState *s, NSArray *children) {
    ++s.ownDepth; s.enteringOwn = YES;
    @try {
        SEL selector = NSSelectorFromString(@"setChildrenConfig:");
        // The only enhanced write: same native setter and synchronous callback.
        ((void (*)(id, SEL, id))objc_msgSend)(s.config, selector, children);
    } @finally { s.enteringOwn = NO; --s.ownDepth; }
}
static void RFinish(KS999HCRState *s, NSUInteger revision, NSArray *sent,
                    NSDictionary *before, long long previous, BOOL preserve) {
    if (s.revision != revision || s.lost) return; // New authority wins reentry.
    if (!RLease(s) || !RFullValid(s) || !RSame(RGet(s.config, @"childrenConfig"), sent)) { RLose(s); return; }
    long long selected = 0;
    BOOL valid = RCoherent(s, sent, &selected) && RProtected(s, before) && (!preserve || selected == previous);
    if (s.revision != revision || s.lost) return;
    if (valid) { s.applied = sent; return; }
    // Quarantine this binding. Only a verified native readback can be recorded
    // after rollback. Neither outcome grants permission for another write.
    s.protectionFailed = YES;
    s.applied = nil;
    @try {
        if (RIdle(s) && RFullValid(s) && RSame(RGet(s.config, @"childrenConfig"), sent) &&
            !s.lost && s.revision == revision && !RSame(sent, s.full)) {
            RPut(s, s.full);
            long long restored = 0;
            if (RFullValid(s) && RCoherent(s, s.full, &restored) && RProtected(s, before) &&
                (!RContainsPage(s.full, previous) || restored == previous) &&
                !s.lost && s.revision == revision) s.applied = s.full;
        }
    } @finally { RLose(s); }
}
static KS999HCRState *RFindConfig(id config) {
    return config ? [RByConfig objectForKey:config] : nil;
}
static KS999HCRState *RBind(UIViewController *box) {
    if (!RExact(box, @"KSCubeBoxViewController")) return nil;
    KS999HCRState *old = [RStates objectForKey:box];
    id config = RGet(box, @"cubeBoxPageConfig");
    if (old && old.config == config) {
        if (!config || RFindConfig(config) != old) { RLose(old); return nil; }
        return old; // Lost binding cannot reacquire from its filtered snapshot.
    }
    if (old) { if (old.config) [RRetiredConfigs addObject:old.config]; RLose(old); }
    if (!config || [RRetiredConfigs containsObject:config]) return nil;
    UIViewController *root = nil; UIView *top = nil;
    if (!RRole(box, config, &root, &top)) return nil;
    KS999HCRState *other = RFindConfig(config);
    if ((other && other.box != box) || (!other && [RManagedConfigs containsObject:config])) {
        [RRetiredConfigs addObject:config]; RLose(other); return nil;
    }
    NSArray *children = RGet(config, @"childrenConfig"), *stamps = RStamps(children, config);
    if (!stamps) return nil;
    // A newly bound home owner can replace a previously confirmed directory.
    ks999_invalidateHomeChannelCatalog();
    KS999HCRState *s = [KS999HCRState new];
    s.box = box; s.root = root; s.top = top; s.config = config;
    s.full = children; s.stamps = stamps; s.applied = children; s.revision = 1; s.pending = YES;
    [RStates setObject:s forKey:box];
    [RByConfig setObject:s forKey:config];
    [RManagedConfigs addObject:config];
    return s;
}
static void RRefreshOnce(KS999HCRState *s) {
    if (!s || s.lost || s.protectionFailed) return;
    if (s.processing || s.ownDepth || s.updateDepth || s.nativeDepth || RUpdateDepth) { s.pending = YES; return; }
    if (!RLease(s) || !RFullValid(s)) { RLose(s); return; }
    NSArray *current = RGet(s.config, @"childrenConfig");
    if (!RSame(current, s.applied) && !RSame(current, s.full)) { RLose(s); return; }
    if (!RIdle(s)) { s.pending = YES; return; }
    long long selected = 0;
    // Native titles and pager can settle on different callbacks. Never write
    // during disagreement. The next refresh checks ownership and order again.
    if (!RCoherent(s, current, &selected)) {
        if (!s.lost) s.pending = YES;
        return;
    }
    NSArray *plan = RPlan(s, selected); if (!plan) { RLose(s); return; }
    s.pending = NO;
    if (RSame(plan, current)) { s.applied = current; return; }
    NSDictionary *before = RProtection(s); if (!before) { RLose(s); return; }
    NSUInteger revision = ++s.revision;
    s.projection = plan;
    @try {
        RPut(s, plan);
        RFinish(s, revision, plan, before, selected, RContainsPage(plan, selected));
    } @catch (NSException *exception) { RLose(s); @throw exception; }
    @finally { s.projection = nil; }
}

static void RRefreshState(KS999HCRState *s) {
    @try {
        RRefreshOnce(s);
        // Exactly one tail recomputation; later reentry awaits existing callback.
        if (s.pending && !s.lost && !s.processing && !s.ownDepth && !s.updateDepth && !s.nativeDepth && !RUpdateDepth && RIdle(s))
            RRefreshOnce(s);
    } @catch (__unused NSException *exception) {
        // Includes self-initiated setter/rollback failure. This is NOT the
        // upstream original-call boundary and must not escape a root callback.
        if (s) RLose(s);
    }
}

// The last live root can read the management directory while a pushed settings
// controller has detached its view. A different window may not borrow the root.
UIViewController *ks999_homeChannelRoot(void) {
    if (!NSThread.isMainThread || !RInstalled) return nil;
    UIViewController *root = RRoot;
    UIWindow *window = RRootWindow;
    if (!root || !window || window.hidden || window.alpha <= 0.01 || root.isBeingDismissed) return nil;
    UIWindow *attached = root.viewIfLoaded.window;
    if (attached && attached != window) return nil;
    if (!attached) {
        UINavigationController *nav = root.navigationController;
        if (!nav || nav.viewIfLoaded.window != window || root.parentViewController != nav) return nil;
    }
    if (@available(iOS 13.0, *)) {
        UIWindowScene *scene = window.windowScene;
        if (!scene || (scene.activationState != UISceneActivationStateForegroundActive &&
                       scene.activationState != UISceneActivationStateForegroundInactive)) return nil;
    }
    return root;
}
UIViewController *ks999_boundHomeChannelBox(UIViewController *root) {
    if (!NSThread.isMainThread || !root || root != RRoot) return nil;
    UIViewController *box = RGet(root, @"selectedVC");
    long long page = 0;
    if (RExact(box, @"KSCubeBoxViewController") && box.parentViewController == root &&
        RNumber(box, @"cubePageId", &page) && page == 1) return box;
    box = RCurrentBox;
    return box.parentViewController == root ? box : nil;
}
static BOOL RRemember(UIViewController *root) {
    long long page = 0;
    if (!RExact(root, @"KSCubeRootViewController") || !RNumber(root, @"cubePageId", &page) || page != 200) return NO;
    UIWindow *window = root.viewIfLoaded.window;
    if (!window || window.hidden || window.alpha <= 0.01) return NO;
    if (@available(iOS 13.0, *)) {
        if (!window.windowScene || window.windowScene.activationState == UISceneActivationStateBackground ||
            window.windowScene.activationState == UISceneActivationStateUnattached) return NO;
    }
    if (root != RRoot || window != RRootWindow) {
        if (RCurrentTop) ks999_syncHomeChannelCenter(RCurrentTop, NO);
        RRoot = root; RRootWindow = window; RCurrentBox = nil; RCurrentTop = nil;
        RLastSize = CGSizeZero;
        RWasHomeSelected = NO;
        ks999_invalidateHomeChannelCatalog();
    }
    return YES;
}
static BOOL RIsDirectoryConfig(id config) {
    UIViewController *root = RRoot;
    if (!root || !config) return NO;
    id parent = RGet(root, @"cubeBoxPageConfig");
    if (config == parent) return YES;
    long long page = 0;
    return parent && RGet(config, @"parent") == parent && RNumber(config, @"cubePageId", &page) && page == 1;
}
// The root can still point at Featured while Home is already sliding onscreen.
// Only the previously selected, still-bound Home may prepare its own views.
BOOL ks999_canPresentAttachedHomeChannel(UIView *top) {
    if (!NSThread.isMainThread || !RInstalled || !top || top != RCurrentTop) return NO;
    UIViewController *root = ks999_homeChannelRoot(), *box = RCurrentBox;
    UIWindow *window = RRootWindow;
    if (!root || !box || !window || root.isBeingDismissed || box.isBeingDismissed || box.parentViewController != root ||
        root.viewIfLoaded.window != window || box.viewIfLoaded.window != window || top.window != window ||
        ks999_boundHomeChannelBox(root) != box) return NO;
    CGRect topInRoot = [root.view convertRect:top.bounds fromView:top];
    CGRect visibleTop = CGRectIntersection(topInRoot, root.view.bounds);
    if (!RVisible(root.viewIfLoaded) || !RVisible(box.viewIfLoaded) || !RVisible(top) ||
        CGRectIsNull(visibleTop) || visibleTop.size.width <= 0.5 || visibleTop.size.height <= 0.5) return NO;
    if (@available(iOS 13.0, *)) {
        if (!window.windowScene || window.windowScene.activationState != UISceneActivationStateForegroundActive) return NO;
    }
    KS999HCRState *s = [RStates objectForKey:box];
    if (!s || s.top != top || s.root != root || s.box != box || !RBinding(s)) return NO;
    return RRoot == root && RCurrentBox == box && RCurrentTop == top && RRootWindow == window &&
        [RStates objectForKey:box] == s;
}
static void RSyncPresentation(KS999HCRState *s) {
    if (!s || s.top != RCurrentTop || s.root != RRoot || s.box != RCurrentBox ||
        s.processing || s.ownDepth || s.nativeDepth || s.updateDepth || RUpdateDepth) return;
    UIView *top = s.top;
    if (!top) return;
    // Selection controls pager mutations, not the appearance of an attached home.
    BOOL active = !s.lost && !s.protectionFailed && s.applied.count && s.applied.count < s.full.count &&
        top.window && top.window == RRootWindow &&
        (RGet(s.root, @"selectedVC") == s.box ? RBinding(s) : ks999_canPresentAttachedHomeChannel(top)) &&
        RSame(RGet(s.config, @"childrenConfig"), s.applied);
    ks999_syncHomeChannelCenter(top, active);
}
// One main-queue handoff for a top event or unsettled transition. It always
// resolves the current selection again and never replays a saved write.
static void RSchedule(UIViewController *box) {
    if (!box || RRefreshQueued) return;
    RRefreshQueued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        RRefreshQueued = NO;
        UIViewController *root = ks999_homeChannelRoot();
        if (root) ks999_refreshHomeChannelsForController(root);
    });
}
void ks999_homeChannelTopDidChange(UIView *top) {
    if (!NSThread.isMainThread || !RInstalled || !top.window) return;
    @try {
        UIViewController *box = RGet(top, @"boxVC");
        long long page = 0;
        if (!RExact(box, @"KSCubeBoxViewController") || !RNumber(box, @"cubePageId", &page) || page != 1 ||
            RGet(box, @"boxBarView") != top || top.superview != box.viewIfLoaded || !RRemember(box.parentViewController)) return;
        KS999HCRState *s = [RStates objectForKey:box];
        if (s && (s.processing || s.ownDepth || s.updateDepth || s.nativeDepth)) return;
        if (s && s.top == top) RSyncPresentation(s);
        RSchedule(box);
    } @catch (__unused NSException *e) { }
}
// No catalog, stamp or policy work on a stable layout, and no tree discovery.
void ks999_homeChannelRootLayout(UIViewController *root) {
    if (!NSThread.isMainThread || !RInstalled || !root.viewIfLoaded.window || RRefreshQueued) return;
    @try {
        if (root != RRoot || root.viewIfLoaded.window != RRootWindow) {
            if (RRemember(root)) RSchedule(root);
            return;
        }
        UIViewController *box = RGet(root, @"selectedVC");
        long long page = 0;
        if (!RExact(box, @"KSCubeBoxViewController") || !RNumber(box, @"cubePageId", &page) || page != 1) {
            // Losing selection is not a detach; keep the title group in its own coordinates.
            RWasHomeSelected = NO;
            return;
        }
        BOOL returnedHome = !RWasHomeSelected || RCurrentBox != box;
        RWasHomeSelected = YES;
        KS999HCRState *s = [RStates objectForKey:box];
        if (s && (s.ownDepth || s.nativeDepth || s.processing || s.updateDepth)) return;
        if (returnedHome || RCurrentTop != RGet(box, @"boxBarView") || s.pending ||
            !CGSizeEqualToSize(RLastSize, RCurrentTop.bounds.size)) RSchedule(box);
    } @catch (__unused NSException *e) { }
}

static void RSetChildren(id config, SEL selector, id input) {
    if (!NSThread.isMainThread) { ROrigSet(config, selector, input); return; }
    KS999HCRState *s = nil;
    id outgoing = input; NSDictionary *before = nil;
    NSUInteger revision = 0; long long previous = 0;
    BOOL enhanced = NO, directOwn = NO, directoryInput = NO;
    // PREPARE failures must never swallow the native setter invocation.
    @try {
        s = RFindConfig(config);
        if (s && s.ownDepth && s.enteringOwn) {
            // The immediate own call is distinct from any nested native input.
            s.enteringOwn = NO; directOwn = YES;
        }
        if (!s && RIsDirectoryConfig(config)) {
            directoryInput = YES;
            ks999_invalidateHomeChannelCatalog();
        }
        // A lost writer cannot refresh its snapshot, but later native inputs
        // still revoke any read-only confirmation of its old full directory.
        if (!directOwn && s && (s.lost || s.protectionFailed)) ks999_invalidateHomeChannelCatalog();
        if (!directOwn && s && !s.lost && !s.protectionFailed) {
            if (!RLease(s)) RLose(s);
            else if (s.processing && RSame(input, s.projection)) {
                // Synchronous echo of the in-flight list belongs to the same
                // transaction. Its outer finish must still check protection.
                s.pending = YES;
            } else {
                NSArray *stamps = RStamps(input, config);
                if (!stamps) RLose(s);
                else {
                    BOOL replay = RSame(input, s.applied) && !RSame(input, s.full);
                    // Only the current outer transaction may project a list.
                    BOOL nested = s.processing || s.ownDepth || s.updateDepth || s.nativeDepth || RUpdateDepth;
                    s.projection = nil;
                    ks999_invalidateHomeChannelCatalog();
                    revision = ++s.revision; s.pending = YES;
                    if (!replay) {
                        s.full = input; s.stamps = stamps;
                    }
                    // A replay of applied is never a new full and is passed as-is.
                    if (!replay && !nested && RIdle(s) && RCoherent(s, RGet(config, @"childrenConfig"), &previous)) {
                        NSArray *plan = RPlan(s, previous);
                        if (plan && !RSame(plan, input)) {
                            before = RProtection(s);
                            if (before && !s.lost && s.revision == revision) {
                                outgoing = plan; enhanced = YES; s.projection = plan; s.pending = NO;
                            }
                        }
                    }
                }
            }
        }
    } @catch (__unused NSException *exception) {
        if (s) { if (enhanced) s.projection = nil; RLose(s); }
        outgoing = input; enhanced = NO;
    }
    // ORIGINAL boundary: exactly one call; native exceptions propagate intact.
    if (s) ++s.nativeDepth;
    @try { ROrigSet(config, selector, outgoing); }
    @catch (NSException *exception) {
        if (enhanced) s.projection = nil;
        if (s) RLose(s);
        @throw exception;
    }
    @finally { if (s) --s.nativeDepth; }
    if (directOwn || !s || s.lost) {
        if (enhanced) s.projection = nil;
        if (directoryInput && !RUpdateDepth) ks999_requestHomeChannelCatalog();
        return;
    }
    @try {
        if (enhanced) {
            @try { RFinish(s, revision, outgoing, before, previous, RContainsPage(outgoing, previous)); }
            @finally { s.projection = nil; }
        } else if (revision && s.revision == revision) {
            NSArray *actual = RGet(config, @"childrenConfig");
            if (s.revision == revision && !s.lost && RSame(actual, outgoing)) s.applied = actual;
        }
        if (s.pending && !s.ownDepth && !s.updateDepth && !s.nativeDepth && !RUpdateDepth) RRefreshState(s);
        if (s.box == RCurrentBox && !s.processing && !s.nativeDepth && !s.updateDepth) RSyncPresentation(s);
        if (!ks999_homeChannelCatalogIsConfirmed()) ks999_requestHomeChannelCatalog();
    } @catch (__unused NSException *exception) { RLose(s); }
}

static void RUpdate(id box, SEL selector, id config) {
    if (!NSThread.isMainThread) { ROrigUpdate(box, selector, config); return; }
    KS999HCRState *s = [RStates objectForKey:box];
    if (s && (s.config != config || s.lost || s.protectionFailed)) {
        if (s.config != config) RLose(s);
        else ks999_invalidateHomeChannelCatalog();
    }
    ++RUpdateDepth; if (s) ++s.updateDepth;
    @try { ROrigUpdate(box, selector, config); }
    @catch (NSException *exception) { if (s) RLose(s); @throw exception; }
    @finally { if (s) --s.updateDepth; --RUpdateDepth; }
    // Stable-boundary preparation is enhancement code only; never replaces or
    // swallows an exception from the original call above.
    @try {
        if (!RUpdateDepth) {
            if (RExact(box, @"KSCubeRootViewController")) {
                if (RRemember(box)) {
                    ks999_invalidateHomeChannelCatalog();
                    // A top event nested in this update deferred its geometry until now.
                    if (RCurrentBox && RCurrentTop.window == RRootWindow)
                        RSyncPresentation([RStates objectForKey:RCurrentBox]);
                    RSchedule(box);
                }
                return;
            }
            long long page = 0;
            if (!RExact(box, @"KSCubeBoxViewController") || !RNumber(box, @"cubePageId", &page) || page != 1) return;
            s = RBind(box);
            if (s && !s.lost) {
                if (s.ownDepth || s.processing || s.nativeDepth) s.pending = YES;
                else {
                    RRefreshState(s);
                    if (s.top.window) {
                        RSyncPresentation(s);
                        RSchedule(box);
                    }
                }
            }
            if (!ks999_homeChannelCatalogIsConfirmed()) ks999_requestHomeChannelCatalog();
        }
    } @catch (__unused NSException *exception) { if (s) RLose(s); }
}

NSArray<NSDictionary<NSString *, id> *> *ks999_homeChannelRuntimeCatalog(UIViewController *box, id config) {
    if (!NSThread.isMainThread) return @[];
    KS999HCRState *s = [RStates objectForKey:box];
    if (!s) {
        if (!config) return nil;
        if ([RRetiredConfigs containsObject:config]) return @[];
        if (RFindConfig(config) || [RManagedConfigs containsObject:config]) return @[];
        return nil;
    }
    @try {
        // A lost writer can only expose the complete, unchanged native list.
        // A filtered list requires a live lease to identify omitted children.
        NSUInteger revision = s.revision;
        if (s.box != box || s.config != config || s.ownDepth || s.updateDepth || s.processing ||
            s.nativeDepth || RUpdateDepth || s.protectionFailed || [RRetiredConfigs containsObject:config] ||
            (s.lost && !RSame(s.full, s.applied)) || !RBinding(s) || !RFullValid(s) ||
            !RMatches(s, s.applied, NULL)) return @[];
        if (RFindConfig(config) != s) return @[];
        NSMutableArray *entries = [NSMutableArray arrayWithCapacity:s.full.count];
        for (NSUInteger i = 0; i < s.full.count; i++) {
            id title = RGet(RGet(s.full[i], @"barConfig"), @"title");
            [entries addObject:@{@"id": [[NSString alloc] initWithString:s.stamps[i][@"id"]],
                                 @"title": [[NSString alloc] initWithString:title]}];
        }
        if (!RBinding(s) || !RFullValid(s) || !RSame(RGet(config, @"childrenConfig"), s.applied) ||
            [RStates objectForKey:box] != s || s.revision != revision) return @[];
        return [entries copy];
    } @catch (__unused NSException *exception) { return @[]; }
}

void ks999_requestHomeChannelCatalog(void) {
    if (!NSThread.isMainThread) return;
    NSArray<NSDictionary<NSString *, id> *> *catalog = ks999_readLiveHomeChannelCatalog();
    if (catalog.count) ks999_acceptHomeChannelCatalog(catalog);
}

void ks999_refreshHomeChannelsForController(UIViewController *controller) {
    if (!NSThread.isMainThread) {
        __weak UIViewController *weakController = controller;
        dispatch_async(dispatch_get_main_queue(), ^{ ks999_refreshHomeChannelsForController(weakController); });
        return;
    }
    if (!controller) return;
    @try {
        BOOL fromRoot = RExact(controller, @"KSCubeRootViewController");
        UIViewController *root = fromRoot ? controller : controller.parentViewController;
        if (!RExact(root, @"KSCubeRootViewController")) return;
        if (RInstalled && !RRemember(root)) return;
        UIViewController *box = RGet(root, @"selectedVC");
        long long page = 0;
        if (!RExact(box, @"KSCubeBoxViewController") || !RNumber(box, @"cubePageId", &page) || page != 1) {
            if (fromRoot) RWasHomeSelected = NO;
            if (fromRoot && RInstalled && !ks999_homeChannelCatalogIsConfirmed()) ks999_requestHomeChannelCatalog();
            return;
        }
        if ((!fromRoot && controller != box) || box.parentViewController != root) return;
        UIView *top = RGet(box, @"boxBarView");
        if (!RExact(top, @"KSCubeRFTopBarView") || RGet(top, @"boxVC") != box ||
            top.superview != box.viewIfLoaded || !top.window || top.window != root.viewIfLoaded.window) return;
        KS999HCRState *s = nil;
        if (RInstalled) {
            s = [RStates objectForKey:box];
            if (RUpdateDepth || s.ownDepth || s.processing || s.nativeDepth || s.updateDepth) return;
            // Ordinary inner swipes need no rebind, directory rebuild or gesture changes.
            if (!fromRoot && RWasHomeSelected && RCurrentBox == box && s && !s.pending && RCurrentTop == top &&
                s.top == top && s.config == RGet(box, @"cubeBoxPageConfig") && !s.lost && !s.protectionFailed) return;
            if (RCurrentTop && RCurrentTop != top) ks999_syncHomeChannelCenter(RCurrentTop, NO);
            RCurrentBox = box; RCurrentTop = top; RLastSize = top.bounds.size;
            s = RBind(box);
            if (s && s.pending && !s.lost) RRefreshState(s);
            if (!ks999_homeChannelCatalogIsConfirmed()) ks999_requestHomeChannelCatalog();
        } else if (!fromRoot) return;
        // A synchronous native refresh may have selected a different page or top.
        if (RGet(root, @"selectedVC") != box || top != RGet(box, @"boxBarView") ||
            box.parentViewController != root || !top.window || top.window != root.viewIfLoaded.window) return;
        RWasHomeSelected = YES;
        ks999_homeChannelSortSelectionDidSettle(top);
        if (s) RSyncPresentation(s);
        else ks999_syncHomeChannelCenter(top, NO);
    } @catch (__unused NSException *e) { }
}
void ks999_refreshHomeChannels(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ ks999_refreshHomeChannels(); }); return; }
    if (!RInstalled) return;
    UIViewController *box = RCurrentBox;
    KS999HCRState *s = box ? [RStates objectForKey:box] : nil;
    if (s && !s.lost) s.pending = YES;
    UIViewController *root = ks999_homeChannelRoot();
    if (root) ks999_refreshHomeChannelsForController(root);
}
BOOL ks999_installHomeChannelHooks(void) {
    if (!NSThread.isMainThread) return NO;
    if (RInstalled) return YES;
    Class config = NSClassFromString(@"KSCubeBoxPageConfig"), box = NSClassFromString(@"KSCubeBoxViewController");
    SEL setter = NSSelectorFromString(@"setChildrenConfig:"), update = NSSelectorFromString(@"updateWithPageConfig:");
    // Validate the WHOLE hook group before either registration. Per-instance
    // private reads are separately checked immediately at every invocation.
    if (!RClassABI(config, setter, "v24@0:8@16") || !RClassABI(box, update, "v24@0:8@16")) return NO;
    RRetiredConfigs = [NSHashTable hashTableWithOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality];
    RStates = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality
                                  valueOptions:NSPointerFunctionsStrongMemory];
    RManagedConfigs = [NSHashTable hashTableWithOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality];
    RByConfig = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality
                                   valueOptions:NSPointerFunctionsWeakMemory];
    MSHookMessageEx(config, setter, (IMP)RSetChildren, (IMP *)&ROrigSet);
    MSHookMessageEx(box, update, (IMP)RUpdate, (IMP *)&ROrigUpdate);
    RInstalled = YES;
    RObserver = [NSNotificationCenter.defaultCenter addObserverForName:KS999HomeChannelPreferencesDidChangeNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            ks999_refreshHomeChannels(); // Latest prefs read inside RPlan, no payload.
        }];
    ks999_refreshHomeChannels();
    return YES;
}
