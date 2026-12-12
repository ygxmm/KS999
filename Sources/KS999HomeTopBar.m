#import "KS999HomeTopBar.h"
#import "KS999Config.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <substrate.h>
#include <math.h>
#include <string.h>

// Non-authoritative, main-thread-only enhancement. All native objects in a lease are weak.
@interface KS999HTResource : NSObject
@property(nonatomic, weak) UIView *view;
@property(nonatomic, weak) UIView *parent;
@property(nonatomic, copy) NSString *role;
@property(nonatomic) NSInteger page;
@property(nonatomic) BOOL hiddenBaseline;
@property(nonatomic) BOOL ownsHidden;
@property(nonatomic) BOOL ownsTransform;
@property(nonatomic) CGAffineTransform applied;
@property(nonatomic) CGRect boundsBaseline;
@property(nonatomic) CGRect frameBaseline;
@property(nonatomic) CGRect rectBaseline;
@property(nonatomic) CGFloat alphaBaseline;
@property(nonatomic) CGAffineTransform transformBaseline;
@property(nonatomic) BOOL blockedHidden;
@property(nonatomic) BOOL blockedTransform;
@end
@implementation KS999HTResource
@end
// Immutable commit guards also keep only weak native references.
@interface KS999HTGuard : NSObject
@property(nonatomic, weak) UIView *view;
@property(nonatomic, weak) UIView *parent;
@property(nonatomic) CGRect frame;
@property(nonatomic) CGRect bounds;
@property(nonatomic) CGAffineTransform transform;
@property(nonatomic) CGFloat alpha;
@property(nonatomic) BOOL hidden;
@end
@implementation KS999HTGuard
@end
@interface KS999HTPlan : NSObject
@property(nonatomic, weak) UIView *top;
@property(nonatomic, weak) UIViewController *box;
@property(nonatomic, weak) UIViewController *root;
@property(nonatomic, weak) UIViewController *selected;
@property(nonatomic, weak) UIScrollView *scroll;
@property(nonatomic, weak) UIScrollView *rootScroll;
@property(nonatomic, weak) UIScrollView *titles;
@property(nonatomic, weak) UIPanGestureRecognizer *pan;
@property(nonatomic, weak) UIWindow *window;
@property(nonatomic, strong) NSArray<KS999HTResource *> *items;
@property(nonatomic, strong) KS999HTResource *current;
@property(nonatomic, strong) KS999HTResource *line;
@property(nonatomic, strong) KS999HTResource *edit;
@property(nonatomic, weak) UIView *indicator;
@property(nonatomic) NSInteger index;
@property(nonatomic) NSInteger page;
@property(nonatomic, copy) NSArray<KS999HTGuard *> *protectedBaseline;
@property(nonatomic, copy) NSArray<KS999HTGuard *> *leftButtons;
@property(nonatomic, copy) NSArray<KS999HTGuard *> *rightButtons;
@property(nonatomic) CGFloat delta;
@property(nonatomic) BOOL applied;
@end
@implementation KS999HTPlan
@end
@interface KS999HTState : NSObject
@property(nonatomic, weak) UIView *top;
@property(nonatomic, strong) KS999HTPlan *plan;
@property(nonatomic, strong) NSMutableArray<KS999HTPlan *> *deferred;
@property(nonatomic) NSUInteger depth;
@property(nonatomic) NSUInteger mutationDepth;
@property(nonatomic) NSUInteger revision;
@property(nonatomic) BOOL busy;
@property(nonatomic) BOOL pending;
@property(nonatomic) BOOL needsNative;
@property(nonatomic) BOOL nativeFailed;
@end
@implementation KS999HTState
@end
static NSMapTable<UIView *, KS999HTState *> *ks999_htStates;
static BOOL ks999_htInstalled, ks999_htScanning;
static id ks999_htObserver;

static BOOL HTABI(Class cls, SEL sel, const char *types) {
    Method method = cls ? class_getInstanceMethod(cls, sel) : NULL;
    return method && strcmp(method_getTypeEncoding(method), types) == 0;
}
static BOOL HTIs(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return object && cls && [object isKindOfClass:cls];
}
static id HTGet(id object, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    if (!object || !HTABI(object_getClass(object), sel, "@16@0:8")) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, sel);
}
static BOOL HTInteger(id object, NSString *name, NSInteger *out) {
    SEL sel = NSSelectorFromString(name);
    if (!object || !HTABI(object_getClass(object), sel, "q16@0:8")) return NO;
    *out = ((NSInteger (*)(id, SEL))objc_msgSend)(object, sel); return YES;
}
static NSArray *HTItems(UIView *top) {
    id value = HTGet(top, @"viewItems");
    return [value isKindOfClass:NSArray.class] && [value count] >= 3 && [value count] <= 32 ? value : nil;
}
static BOOL HTNear(CGFloat a, CGFloat b) { return isfinite(a) && isfinite(b) && fabs(a - b) < 0.05; }
static BOOL HTRectNear(CGRect a, CGRect b) {
    return HTNear(a.origin.x,b.origin.x) && HTNear(a.origin.y,b.origin.y) &&
        HTNear(a.size.width,b.size.width) && HTNear(a.size.height,b.size.height);
}
static BOOL HTIdentity(UIView *view) { return CGAffineTransformEqualToTransform(view.transform, CGAffineTransformIdentity); }
static BOOL HTUnder(UIView *view, UIView *top) {
    for (NSUInteger depth = 0; view && depth < 8; depth++, view = view.superview) if (view == top) return YES;
    return NO;
}
static BOOL HTOwner(KS999HTPlan *p) {
    NSInteger boxPage = 0, rootPage = 0;
    return p.top && p.box && p.root && HTIs(p.top,@"KSCubeRFTopBarView") &&
        object_getClass(p.box) == NSClassFromString(@"KSCubeBoxViewController") &&
        HTIs(p.root,@"KSCubeRootViewController") && p.box.parentViewController == p.root &&
        HTInteger(p.box,@"cubePageId",&boxPage) && boxPage == 1 &&
        HTInteger(p.root,@"cubePageId",&rootPage) && rootPage == 200 &&
        HTGet(p.top,@"boxVC") == p.box && HTGet(p.box,@"boxBarView") == p.top &&
        p.box.viewIfLoaded && p.top.superview == p.box.viewIfLoaded;
}
static BOOL HTLease(KS999HTPlan *p, KS999HTResource *r) {
    UIView *view = r.view;
    if (!HTOwner(p) || !view || !r.parent || view.superview != r.parent || !HTUnder(view,p.top)) return NO;
    if ([r.role isEqualToString:@"item"]) {
        NSArray *items = HTItems(p.top); NSInteger page = 0; NSUInteger matches = 0;
        for (id item in items) if (item == view) matches++;
        // Reordering does not transfer a physical item's page/parent lease.
        return matches == 1 && HTInteger(view,@"cubePageId",&page) && page == r.page;
    }
    return HTGet(p.top,r.role) == view;
}
static BOOL HTSelection(KS999HTPlan *p) {
    NSInteger index = -1, page = 0;
    NSArray *items = HTItems(p.top);
    return p.selected && HTGet(p.box,@"selectedVC") == p.selected &&
        HTInteger(p.box,@"selectedIndex",&index) && index == p.index &&
        index >= 0 && index < (NSInteger)items.count && items[index] == p.current.view &&
        HTInteger(p.selected,@"cubePageId",&page) && page == p.page && HTLease(p,p.current);
}
static BOOL HTVisible(KS999HTPlan *p) {
    UIWindow *window = p.top.window;
    return HTOwner(p) && window && p.window == window && p.box.viewIfLoaded.window == window &&
        p.root.viewIfLoaded.window == window && HTGet(p.root,@"selectedVC") == p.box &&
        HTSelection(p) && !p.box.isBeingDismissed && !p.root.isBeingDismissed &&
        !p.box.transitionCoordinator && !p.root.transitionCoordinator &&
        HTGet(p.box,@"contentScrollView") == p.scroll && p.scroll && p.scroll.delegate == (id)p.box &&
        p.scroll.panGestureRecognizer == p.pan && p.pan.view == p.scroll && p.pan.delegate == (id)p.scroll &&
        HTGet(p.top,@"scrollView") == p.titles && p.titles && p.titles != p.scroll &&
        p.rootScroll && HTGet(p.root,@"contentScrollView") == p.rootScroll;
}
// Tracking begins before gestureRecognizerShouldBegin. It must not invalidate an applied gate lease.
static BOOL HTIdle(KS999HTPlan *p) {
    return !p.scroll.tracking && !p.scroll.dragging && !p.scroll.decelerating &&
        !p.titles.tracking && !p.titles.dragging && !p.titles.decelerating;
}
static NSArray<KS999HTResource *> *HTResources(KS999HTPlan *p) {
    if (!p) return @[];
    NSMutableArray *resources = [NSMutableArray arrayWithArray:p.items ?: @[]];
    if (p.line) [resources addObject:p.line];
    if (p.edit) [resources addObject:p.edit];
    return resources;
}
static KS999HTGuard *HTGuard(UIView *view) {
    if (![view isKindOfClass:UIView.class]) return nil;
    KS999HTGuard *g = [KS999HTGuard new]; g.view = view; g.parent = view.superview;
    g.frame = view.frame; g.bounds = view.bounds; g.transform = view.transform;
    g.hidden = view.hidden; g.alpha = view.alpha; return g;
}
static BOOL HTGuardValid(KS999HTGuard *g) {
    UIView *v = g.view;
    return v && v.superview == g.parent && CGRectEqualToRect(v.frame,g.frame) &&
        CGRectEqualToRect(v.bounds,g.bounds) && CGAffineTransformEqualToTransform(v.transform,g.transform) &&
        v.hidden == g.hidden && v.alpha == g.alpha;
}
static NSArray<KS999HTGuard *> *HTButtonGuards(KS999HTPlan *p, NSString *getter) {
    id buttons = HTGet(p.top,getter);
    if (![buttons isKindOfClass:NSArray.class] || ![buttons count] || [buttons count] > 8) return nil;
    NSMutableArray *guards = [NSMutableArray array];
    for (id button in buttons) {
        KS999HTGuard *g = HTGuard(button);
        if (!g || g.parent != p.top) return nil;
        [guards addObject:g];
    }
    return guards;
}
static BOOL HTButtonIdentity(KS999HTPlan *p, NSString *getter, NSArray<KS999HTGuard *> *guards) {
    id values = HTGet(p.top,getter);
    if (![values isKindOfClass:NSArray.class] || [values count] != guards.count) return NO;
    for (NSUInteger i = 0; i < guards.count; i++) if (values[i] != guards[i].view) return NO;
    return YES;
}
static BOOL HTProtected(KS999HTPlan *p) {
    if (!p.protectedBaseline.count || !HTButtonIdentity(p,@"leftButtons",p.leftButtons) ||
        !HTButtonIdentity(p,@"rightButtons",p.rightButtons) || HTGet(p.top,@"customIndicatorImageView") != p.indicator) return NO;
    for (KS999HTGuard *g in p.protectedBaseline) if (!HTGuardValid(g)) return NO;
    return YES;
}
static BOOL HTCaptureGuards(KS999HTPlan *p) {
    p.leftButtons = HTButtonGuards(p,@"leftButtons"); p.rightButtons = HTButtonGuards(p,@"rightButtons");
    if (!p.leftButtons || !p.rightButtons) return NO;
    NSMutableArray *guards = [NSMutableArray array];
    NSArray *views = @[p.top,p.box.viewIfLoaded,p.root.viewIfLoaded,p.scroll,p.rootScroll,p.titles];
    for (UIView *v in views) { KS999HTGuard *g = HTGuard(v); if (!g) return NO; [guards addObject:g]; }
    if (p.indicator) { KS999HTGuard *g = HTGuard(p.indicator); if (!g) return NO; [guards addObject:g]; }
    [guards addObjectsFromArray:p.leftButtons]; [guards addObjectsFromArray:p.rightButtons];
    for (KS999HTGuard *g in guards) for (KS999HTResource *r in HTResources(p))
        if (g.view == r.view) return NO; // Protected and writable roles must never alias.
    p.protectedBaseline = guards; return YES;
}
static BOOL HTGeometry(KS999HTPlan *p) {
    if (!p.current || !p.line) return NO;
    for (KS999HTResource *r in HTResources(p)) {
        UIView *v = r.view;
        if (!HTLease(p,r) || !CGRectEqualToRect(v.bounds,r.boundsBaseline) || v.alpha != r.alphaBaseline) return NO;
        if (r == p.current || r == p.line) {
            if (!r.ownsTransform || !CGAffineTransformEqualToTransform(v.transform,r.applied) ||
                v.hidden != r.hiddenBaseline || !HTRectNear(v.frame,CGRectOffset(r.frameBaseline,p.delta,0))) return NO;
            CGRect expected = CGRectOffset(r.rectBaseline,p.delta,0);
            if (!HTRectNear([v convertRect:v.bounds toView:p.top],expected) ||
                !HTNear(CGRectGetMidX(expected),CGRectGetMidX(p.top.bounds))) return NO;
        } else if (!v.hidden || !CGRectEqualToRect(v.frame,r.frameBaseline) ||
                   !CGAffineTransformEqualToTransform(v.transform,r.transformBaseline)) return NO;
    }
    return YES;
}
static BOOL HTLive(KS999HTPlan *p) {
    return p.applied && HTVisible(p) && HTItems(p.top).count == p.items.count && HTGeometry(p) && HTProtected(p);
}
static KS999HTResource *HTResource(UIView *view, NSString *role, NSInteger page) {
    if (![view isKindOfClass:UIView.class] || !view.superview) return nil;
    KS999HTResource *r = [KS999HTResource new]; r.view = view; r.parent = view.superview;
    r.role = role; r.page = page; r.hiddenBaseline = view.hidden;
    r.boundsBaseline = view.bounds; r.frameBaseline = view.frame; r.alphaBaseline = view.alpha;
    r.transformBaseline = view.transform; return r;
}
// A lost property never regains write authority merely by again matching our old value.
static BOOL HTOutstanding(KS999HTPlan *p) {
    for (KS999HTResource *r in HTResources(p))
        if (r.view && (r.ownsHidden || r.ownsTransform || r.blockedHidden || r.blockedTransform)) return YES;
    return NO;
}
static void HTPrune(KS999HTState *state) {
    for (KS999HTPlan *old in state.deferred.copy) if (!HTOutstanding(old)) [state.deferred removeObject:old];
}
// Reentrant native work invalidates every still-owned property in this top's mutation.
// This is bookkeeping only: never message native views while revoking write authority.
static void HTBlockPlan(KS999HTPlan *p) {
    for (KS999HTResource *r in HTResources(p)) {
        r.blockedHidden |= r.ownsHidden;
        r.blockedTransform |= r.ownsTransform;
    }
}
static void HTBlockOutstanding(KS999HTState *state) {
    HTBlockPlan(state.plan);
    for (KS999HTPlan *old in state.deferred) HTBlockPlan(old);
    state.needsNative = YES;
}
static BOOL HTReturnRevision(KS999HTState *state, NSUInteger revision) {
    if (state.revision == revision) return YES;
    HTBlockOutstanding(state); return NO;
}
static void HTReturnPlan(KS999HTState *state, KS999HTPlan *p, NSUInteger revision) {
    for (KS999HTResource *r in HTResources(p)) {
        if (!HTReturnRevision(state,revision)) return;
        @try {
            UIView *v = r.view;
            if (!v) { r.ownsHidden = r.ownsTransform = r.blockedHidden = r.blockedTransform = NO; continue; }
            if ((!r.ownsHidden || r.blockedHidden) && (!r.ownsTransform || r.blockedTransform)) continue;
            BOOL leased = HTLease(p,r);
            if (!HTReturnRevision(state,revision)) return;
            if (!leased) {
                r.blockedHidden |= r.ownsHidden; r.blockedTransform |= r.ownsTransform;
                state.needsNative = YES; continue;
            }
            if (r.ownsTransform && !r.blockedTransform) {
                CGAffineTransform now = v.transform;
                if (!HTReturnRevision(state,revision)) return;
                if (CGAffineTransformEqualToTransform(now,r.applied)) {
                    v.transform = CGAffineTransformIdentity;
                    if (!HTReturnRevision(state,revision)) return;
                    BOOL returned = HTLease(p,r) && CGAffineTransformIsIdentity(v.transform);
                    if (!HTReturnRevision(state,revision)) return;
                    if (returned) r.ownsTransform = NO;
                    else { r.blockedTransform = YES; state.needsNative = YES; }
                } else { r.ownsTransform = NO; r.blockedTransform = YES; state.needsNative = YES; }
            }
            if (r.ownsHidden && !r.blockedHidden) {
                BOOL ownedValue = HTLease(p,r) && v.hidden;
                if (!HTReturnRevision(state,revision)) return;
                if (ownedValue) {
                    v.hidden = r.hiddenBaseline;
                    if (!HTReturnRevision(state,revision)) return;
                    BOOL returned = HTLease(p,r) && v.hidden == r.hiddenBaseline;
                    if (!HTReturnRevision(state,revision)) return;
                    if (returned) r.ownsHidden = NO;
                    else { r.blockedHidden = YES; state.needsNative = YES; }
                } else { r.ownsHidden = NO; r.blockedHidden = YES; state.needsNative = YES; }
            }
        } @catch (__unused NSException *e) {
            r.blockedHidden |= r.ownsHidden; r.blockedTransform |= r.ownsTransform;
            state.needsNative = YES;
            if (!HTReturnRevision(state,revision)) return;
        }
    }
}
static void HTReturn(KS999HTState *state) {
    if (!state.deferred) state.deferred = [NSMutableArray array];
    if (state.plan && ![state.deferred containsObject:state.plan]) [state.deferred addObject:state.plan];
    state.plan = nil;
    NSUInteger revision = state.revision;
    state.mutationDepth++;
    @try {
        for (KS999HTPlan *old in state.deferred.copy) {
            if (!HTReturnRevision(state,revision)) break;
            HTReturnPlan(state,old,revision);
        }
        HTPrune(state);
    } @finally { state.mutationDepth--; }
}
// Old resources outside the new plan carry no veto over disjoint healthy resources.
// Overlapping resources require a completed native transaction AND a neutral readback.
static BOOL HTBarriersAllow(KS999HTState *state, KS999HTPlan *candidate, BOOL nativeBoundary) {
    for (KS999HTPlan *old in state.deferred) for (KS999HTResource *r in HTResources(old)) {
        UIView *v = r.view;
        if (!v) continue;
        BOOL overlap = NO;
        for (KS999HTResource *fresh in HTResources(candidate)) if (fresh.view == v) { overlap = YES; break; }
        if (!overlap) continue;
        if (r.ownsTransform || r.blockedTransform) {
            if (!nativeBoundary || !HTIdentity(v)) return NO;
            r.ownsTransform = r.blockedTransform = NO;
        }
        if (r.ownsHidden || r.blockedHidden) {
            if (!nativeBoundary || v.hidden != r.hiddenBaseline) return NO;
            r.ownsHidden = r.blockedHidden = NO;
        }
    }
    HTPrune(state); return YES;
}

static KS999HTPlan *HTCapture(UIView *top) {
    if (!ks999_isHomeTopBarSimplifiedEnabled() || !HTIs(top,@"KSCubeRFTopBarView")) return nil;
    KS999HTPlan *p = [KS999HTPlan new]; p.top = top;
    id box = HTGet(top,@"boxVC"); if (![box isKindOfClass:UIViewController.class]) return nil;
    p.box = box; p.root = p.box.parentViewController;
    if (!HTOwner(p)) return nil;
    p.window = top.window; p.selected = HTGet(box,@"selectedVC");
    NSInteger selectedIndex = -1;
    if (!HTInteger(box,@"selectedIndex",&selectedIndex)) return nil;
    p.index = selectedIndex;
    NSInteger page = 0; if (!HTInteger(p.selected,@"cubePageId",&page)) return nil; p.page = page;
    id scroll = HTGet(box,@"contentScrollView"), titles = HTGet(top,@"scrollView");
    id rootScroll = HTGet(p.root,@"contentScrollView");
    if (![scroll isKindOfClass:UIScrollView.class] || ![titles isKindOfClass:UIScrollView.class] ||
        ![rootScroll isKindOfClass:UIScrollView.class]) return nil;
    p.scroll = scroll; p.titles = titles; p.rootScroll = rootScroll; p.pan = p.scroll.panGestureRecognizer;
    NSArray *items = HTItems(top); if (!items || p.index < 0 || p.index >= (NSInteger)items.count) return nil;
    NSMutableArray *leases = [NSMutableArray array]; NSMutableSet *pages = [NSMutableSet set];
    NSHashTable *objects = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (NSUInteger i = 0; i < items.count; i++) {
        UIView *view = items[i]; NSInteger itemPage = 0;
        if (!HTIs(view,@"KSCubeHomeTopBarItemButton") || !HTInteger(view,@"cubePageId",&itemPage) ||
            [pages containsObject:@(itemPage)] || [objects containsObject:view] || view.superview != p.titles) return nil;
        [pages addObject:@(itemPage)]; [objects addObject:view];
        KS999HTResource *r = HTResource(view,@"item",itemPage); if (!r) return nil;
        [leases addObject:r]; if ((NSInteger)i == p.index) p.current = r;
    }
    p.items = leases;
    p.line = HTResource(HTGet(top,@"slideLineView"),@"slideLineView",0);
    p.edit = HTResource(HTGet(top,@"editBtn"),@"editBtn",0);
    UIView *indicator = HTGet(top,@"customIndicatorImageView");
    if (indicator && ![indicator isKindOfClass:UIView.class]) return nil;
    p.indicator = indicator;
    if (!p.current || p.current.page != p.page || !p.line || !p.edit ||
        [objects containsObject:p.line.view] || [objects containsObject:p.edit.view] || p.line.view == p.edit.view ||
        p.line.parent != p.titles || p.edit.parent != p.titles || p.current.view.hidden || p.line.view.hidden ||
        !HTIdentity(p.current.view) || !HTIdentity(p.line.view)) return nil;
    // A visible, nonempty alternate indicator has no proved relocation contract.
    if (indicator && (!indicator.hidden && !CGRectIsEmpty(indicator.bounds))) return nil;
    if (!HTVisible(p) || !HTIdle(p)) return nil;
    for (KS999HTResource *r in HTResources(p)) if (!HTLease(p,r)) return nil;
    p.current.rectBaseline = [p.current.view convertRect:p.current.view.bounds toView:top];
    p.line.rectBaseline = [p.line.view convertRect:p.line.view.bounds toView:top];
    if (!HTNear(CGRectGetMidX(p.current.rectBaseline),CGRectGetMidX(p.line.rectBaseline))) return nil;
    p.delta = CGRectGetMidX(top.bounds) - CGRectGetMidX(p.current.rectBaseline);
    if (!isfinite(p.delta)) return nil;
    p.current.applied = p.line.applied = CGAffineTransformMakeTranslation(p.delta,0);
    if (!HTCaptureGuards(p)) return nil;
    return p;
}
static BOOL HTCanCommit(KS999HTState *state, KS999HTPlan *p, NSUInteger revision) {
    return state.plan == p && state.revision == revision && !state.needsNative &&
        ks999_isHomeTopBarSimplifiedEnabled() && HTVisible(p) && HTProtected(p);
}
static void HTCommit(KS999HTState *state, BOOL nativeBoundary) {
    if (state.needsNative && !nativeBoundary) return;
    NSUInteger revision = state.revision;
    KS999HTPlan *p = HTCapture(state.top); if (!p) return;
    if (!HTBarriersAllow(state,p,nativeBoundary) || state.revision != revision) return;
    if (nativeBoundary) state.needsNative = NO;
    state.plan = p; // Publish rollback ownership before the first setter.
    state.mutationDepth++;
    @try {
        for (KS999HTResource *r in HTResources(p)) {
            if (!HTCanCommit(state,p,revision) || !HTLease(p,r)) @throw [NSException exceptionWithName:@"KS999HTAbort" reason:nil userInfo:nil];
            if (r != p.current && r != p.line && !r.view.hidden) {
                r.ownsHidden = YES; r.view.hidden = YES;
                if (!HTCanCommit(state,p,revision) || !HTLease(p,r) || !r.view.hidden)
                    @throw [NSException exceptionWithName:@"KS999HTAbort" reason:nil userInfo:nil];
            }
        }
        for (KS999HTResource *r in @[p.current,p.line]) {
            if (!HTCanCommit(state,p,revision) || !HTLease(p,r) || !HTIdentity(r.view)) @throw [NSException exceptionWithName:@"KS999HTAbort" reason:nil userInfo:nil];
            r.ownsTransform = YES; r.view.transform = r.applied;
            if (!HTCanCommit(state,p,revision) || !HTLease(p,r) || !CGAffineTransformEqualToTransform(r.view.transform,r.applied))
                @throw [NSException exceptionWithName:@"KS999HTAbort" reason:nil userInfo:nil];
        }
        p.applied = YES;
        if (!HTCanCommit(state,p,revision) || !HTLive(p)) @throw [NSException exceptionWithName:@"KS999HTAbort" reason:nil userInfo:nil];
    } @catch (__unused NSException *e) {
        state.needsNative = YES; HTReturn(state);
    } @finally { state.mutationDepth--; }
}
static KS999HTState *HTState(UIView *top, BOOL create) {
    KS999HTState *state = [ks999_htStates objectForKey:top];
    if (!state && create) {
        if (!ks999_htStates) ks999_htStates = [NSMapTable weakToStrongObjectsMapTable];
        state = [KS999HTState new]; state.top = top; [ks999_htStates setObject:state forKey:top];
    }
    return state;
}
static void HTReconcile(KS999HTState *state) {
    @try {
        if (state.plan && ks999_isHomeTopBarSimplifiedEnabled() && HTLive(state.plan)) return;
        // Public refresh is not a native geometry handoff. A failed live plan must
        // not immediately overwrite the writer that displaced it.
        if (state.plan && ks999_isHomeTopBarSimplifiedEnabled() && HTSelection(state.plan) && HTVisible(state.plan))
            state.needsNative = YES;
        HTReturn(state);
        if (!ks999_isHomeTopBarSimplifiedEnabled()) return;
        HTCommit(state,NO);
    } @catch (__unused NSException *e) { state.needsNative = YES; HTReturn(state); }
}
static void HTRefresh(UIView *top) {
    if (!NSThread.isMainThread || !top) return;
    KS999HTState *state = HTState(top,ks999_isHomeTopBarSimplifiedEnabled()); if (!state) return;
    state.pending = YES;
    if (state.depth || state.busy || state.mutationDepth) return;
    state.busy = YES;
    @try {
        for (unsigned pass = 0; pass < 2 && state.pending; pass++) {
            state.pending = NO; HTReconcile(state);
        }
    } @finally { state.busy = NO; }
}
// One real native outer transaction restores before orig and captures after it.
// A native callback reentered by our setters cannot legitimize that partial commit.
static KS999HTState *HTBegin(UIView *top) {
    if (!NSThread.isMainThread) return nil;
    KS999HTState *state = HTState(top,ks999_isHomeTopBarSimplifiedEnabled()); if (!state) return nil;
    if (state.mutationDepth || (state.busy && !state.depth)) {
        state.revision++; HTBlockOutstanding(state); state.pending = YES; return nil;
    }
    state.depth++;
    if (state.depth == 1) {
        state.busy = YES; state.nativeFailed = NO;
        @try { HTReturn(state); }
        @catch (__unused NSException *e) { state.needsNative = YES; state.nativeFailed = YES; }
    }
    return state;
}
static void HTEnd(KS999HTState *state, BOOL nativeCompleted) {
    if (!state) return;
    if (!nativeCompleted) state.nativeFailed = YES;
    @try {
        if (state.depth == 1) {
            if (!state.nativeFailed && ks999_isHomeTopBarSimplifiedEnabled()) HTCommit(state,YES);
            else if (state.nativeFailed) state.needsNative = YES;
            if (!ks999_isHomeTopBarSimplifiedEnabled()) HTReturn(state);
        }
    } @catch (__unused NSException *e) { state.needsNative = YES; HTReturn(state); }
    @finally {
        state.depth--;
        if (!state.depth) {
            state.busy = NO;
            if (state.pending) HTRefresh(state.top);
        }
    }
}
static void (*HTOrigResize)(id,SEL,CGSize);
static void (*HTOrigSetup)(id,SEL);
static void (*HTOrigUpdate)(id,SEL,NSInteger,NSInteger,double);
static void (*HTOrigWindow)(id,SEL);
static void (*HTOrigChildren)(id,SEL);
static void (*HTOrigEdit)(id,SEL);
static BOOL (*HTOrigGate)(id,SEL,id);
#define HT_WRAP_VOID(NAME, ORIGINAL) \
static void NAME(id self, SEL cmd) { \
    KS999HTState *state = nil; BOOL completed = NO; \
    @try { @try { state = HTBegin(self); } @catch (__unused NSException *e) { } \
        ORIGINAL(self,cmd); completed = YES; } \
    @finally { @try { HTEnd(state,completed); } @catch (__unused NSException *e) { } } \
}
HT_WRAP_VOID(HTSetup,HTOrigSetup)
HT_WRAP_VOID(HTWindow,HTOrigWindow)
HT_WRAP_VOID(HTChildren,HTOrigChildren)
HT_WRAP_VOID(HTEdit,HTOrigEdit)
static void HTResize(id self, SEL cmd, CGSize size) {
    KS999HTState *state = nil; BOOL completed = NO;
    @try { @try { state = HTBegin(self); } @catch (__unused NSException *e) { }
        HTOrigResize(self,cmd,size); completed = YES; }
    @finally { @try { HTEnd(state,completed); } @catch (__unused NSException *e) { } }
}
static void HTUpdate(id self, SEL cmd, NSInteger from, NSInteger to, double progress) {
    KS999HTState *state = nil; BOOL completed = NO;
    @try { @try { state = HTBegin(self); } @catch (__unused NSException *e) { }
        HTOrigUpdate(self,cmd,from,to,progress); completed = YES; }
    @finally { @try { HTEnd(state,completed); } @catch (__unused NSException *e) { } }
}
static BOOL HTGate(id self, SEL cmd, id gesture) {
    BOOL original = HTOrigGate(self,cmd,gesture); // Never skip or replace native execution.
    if (!original || !NSThread.isMainThread || !ks999_isHomeTopBarSimplifiedEnabled()) return original;
    @try {
        if (object_getClass(self) != NSClassFromString(@"KSCubeBoxViewController")) return original;
        UIView *top = HTGet(self,@"boxBarView"); KS999HTState *state = HTState(top,NO);
        KS999HTPlan *p = state.plan;
        if (state.depth || state.busy || state.mutationDepth || state.needsNative || !p || p.box != self || gesture != p.pan ||
            !HTLive(p) || !ks999_isHomeTopBarSimplifiedEnabled()) return original;
        return NO;
    } @catch (__unused NSException *e) { return original; }
}

static void HTWalk(UIViewController *controller, NSHashTable *seen, NSUInteger depth) {
    if (!controller || depth > 12 || seen.count >= 128 || [seen containsObject:controller]) return;
    [seen addObject:controller];
    // No view getter: never load a controller's view for an optional disabled enhancement.
    if (HTIs(controller,@"KSCubeBoxViewController") && controller.viewIfLoaded) {
        UIView *top = HTGet(controller,@"boxBarView");
        if (HTIs(top,@"KSCubeRFTopBarView")) HTRefresh(top);
    }
    NSArray *children = controller.childViewControllers;
    for (NSUInteger i = 0; i < MIN(children.count,(NSUInteger)32); i++) HTWalk(children[i],seen,depth + 1);
    HTWalk(controller.presentedViewController,seen,depth + 1);
}
void ks999_refreshHomeTopBarForController(UIViewController *controller) {
    if (!NSThread.isMainThread) {
        __weak UIViewController *weakController = controller;
        dispatch_async(dispatch_get_main_queue(), ^{ ks999_refreshHomeTopBarForController(weakController); }); return;
    }
    if (!ks999_htInstalled) return;
    @try {
        // Existing leases must also be returned when the current native hierarchy has left them behind.
        for (UIView *top in ks999_htStates.keyEnumerator.allObjects) HTRefresh(top);
        if (!ks999_isHomeTopBarSimplifiedEnabled()) return;
        UIViewController *root = controller;
        for (NSUInteger depth = 0; root.parentViewController && depth < 12; depth++) root = root.parentViewController;
        HTWalk(root,[NSHashTable weakObjectsHashTable],0);
    } @catch (__unused NSException *e) { }
}
void ks999_refreshHomeTopBars(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ ks999_refreshHomeTopBars(); }); return; }
    if (!ks999_htInstalled || ks999_htScanning) return;
    ks999_htScanning = YES;
    @try {
        for (UIView *top in ks999_htStates.keyEnumerator.allObjects) HTRefresh(top);
        if (!ks999_isHomeTopBarSimplifiedEnabled()) return;
        NSHashTable *seen = [NSHashTable weakObjectsHashTable];
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState != UISceneActivationStateForegroundActive) continue;
            for (UIWindow *window in ((UIWindowScene *)scene).windows) {
                if (!window.hidden && window.alpha > 0) HTWalk(window.rootViewController,seen,0);
            }
        }
    } @catch (__unused NSException *e) { }
    @finally { ks999_htScanning = NO; }
}
BOOL ks999_installHomeTopBarHooks(void) {
    if (!NSThread.isMainThread) return NO;
    if (ks999_htInstalled) return YES;
    Class top = NSClassFromString(@"KSCubeRFTopBarView"), box = NSClassFromString(@"KSCubeBoxViewController");
    Class root = NSClassFromString(@"KSCubeRootViewController"), item = NSClassFromString(@"KSCubeHomeTopBarItemButton");
    if (!top || !box || !root || !item) return NO;
    const char *lifeNames[] = {"resizeSubviewsForSize:","setupSubviews","updateTopBarViewWithFromIndex:toIndex:progress:",
        "didMoveToWindow","cubeBoxPageConfigChildrenUpdate","updateEditButtonShowIfNeeded"};
    const char *lifeTypes[] = {"v32@0:8{CGSize=dd}16","v16@0:8","v40@0:8q16q24d32","v16@0:8","v16@0:8","v16@0:8"};
    for (unsigned i = 0; i < 6; i++) if (!HTABI(top,sel_registerName(lifeNames[i]),lifeTypes[i])) return NO;
    if (!HTABI(box,sel_registerName("p_shouldBeginScrollGesture:"),"B24@0:8@16")) return NO;
    const char *topGetters[] = {"boxVC","viewItems","scrollView","slideLineView","customIndicatorImageView","editBtn","leftButtons","rightButtons"};
    for (unsigned i = 0; i < sizeof(topGetters) / sizeof(topGetters[0]); i++)
        if (!HTABI(top,sel_registerName(topGetters[i]),"@16@0:8")) return NO;
    for (Class cls in @[box,root]) {
        for (NSString *name in @[@"selectedVC",@"contentScrollView",@"boxBarView"])
            if (!HTABI(cls,NSSelectorFromString(name),"@16@0:8")) return NO;
        if (!HTABI(cls,sel_registerName("cubePageId"),"q16@0:8")) return NO;
    }
    if (!HTABI(box,sel_registerName("selectedIndex"),"q16@0:8") ||
        !HTABI(item,sel_registerName("cubePageId"),"q16@0:8")) return NO;
    // UIKit struct ABI is standard; private dispatch shapes above are gated as one optional group.
    if (!HTABI(UIView.class,@selector(transform),"{CGAffineTransform=dddddd}16@0:8") ||
        !HTABI(UIView.class,@selector(setTransform:),"v64@0:8{CGAffineTransform=dddddd}16")) return NO;
    // Selectors are hooked only on their responsible classes, never shared-IMP-wide patches.
    MSHookMessageEx(top,sel_registerName(lifeNames[0]),(IMP)HTResize,(IMP *)&HTOrigResize);
    MSHookMessageEx(top,sel_registerName(lifeNames[1]),(IMP)HTSetup,(IMP *)&HTOrigSetup);
    MSHookMessageEx(top,sel_registerName(lifeNames[2]),(IMP)HTUpdate,(IMP *)&HTOrigUpdate);
    MSHookMessageEx(top,sel_registerName(lifeNames[3]),(IMP)HTWindow,(IMP *)&HTOrigWindow);
    MSHookMessageEx(top,sel_registerName(lifeNames[4]),(IMP)HTChildren,(IMP *)&HTOrigChildren);
    MSHookMessageEx(top,sel_registerName(lifeNames[5]),(IMP)HTEdit,(IMP *)&HTOrigEdit);
    MSHookMessageEx(box,sel_registerName("p_shouldBeginScrollGesture:"),(IMP)HTGate,(IMP *)&HTOrigGate);
    ks999_htInstalled = YES;
    ks999_htObserver = [NSNotificationCenter.defaultCenter addObserverForName:KS999HomeTopBarPreferencesDidChangeNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { ks999_refreshHomeTopBars(); }];
    if (ks999_isHomeTopBarSimplifiedEnabled()) ks999_refreshHomeTopBars();
    return YES;
}
