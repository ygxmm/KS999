#import "KS999HomeChannelSort.h"
#import "KS999HomeChannelPreferences.h"
#import <UIKit/UIKit.h>
#import "KS999HomeChannelButtons.h"
#import "KS999HomeChannelCenter.h"
#import "KS999HomeChannelRuntime.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <substrate.h>
#include <string.h>

// Non-authoritative enhancement. Only editBtn.hidden is ever written.
@interface KS999HCSortState : NSObject
@property(nonatomic, weak) UIView *top;
@property(nonatomic, weak) UIView *edit;
@property(nonatomic, weak) UIView *parent;
@property(nonatomic, weak) UIViewController *box;
@property(nonatomic, weak) UIViewController *root;
@property(nonatomic, weak) id config;
@property(nonatomic) BOOL baseline;
@property(nonatomic) BOOL owned;
@property(nonatomic) BOOL blocked;
@property(nonatomic) BOOL pending;
@property(nonatomic) NSUInteger revision;
@property(nonatomic) NSUInteger depth;
@end
@implementation KS999HCSortState
@end

static NSMapTable<UIView *, KS999HCSortState *> *HCSStates;
static id HCSObserver;
static __weak UIView *HCSCurrentTop;
static BOOL HCSInstalled;
typedef void (*HCSNative)(id, SEL);
static HCSNative HCSOrigEdit, HCSOrigChildren, HCSOrigWindow;

// Synchronous, thread-local provenance, not exception-name heuristics. Each
// enhancement boundary retains a native sentinel only until that call unwinds.
@interface KS999HCSortExceptionScope : NSObject
@property(nonatomic, strong) NSException *nativeException;
@property(nonatomic, unsafe_unretained) KS999HCSortExceptionScope *previous;
@end
@implementation KS999HCSortExceptionScope
@end
static __thread void *HCSExceptionScopes;
static void HCSCallNative(id self, SEL cmd, HCSNative orig) {
    @try { orig(self, cmd); }
    @catch (NSException *e) {
        for (KS999HCSortExceptionScope *scope = (__bridge id)HCSExceptionScopes; scope; scope = scope.previous)
            scope.nativeException = e;
        @throw; // Same object; callers' enhancement catches must not consume it.
    }
}

static BOOL HCSABI(Class cls, SEL sel, const char *types) {
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    return m && strcmp(method_getTypeEncoding(m), types) == 0;
}
static id HCSGet(id obj, NSString *name) {
    SEL sel = NSSelectorFromString(name);
    if (!obj || !HCSABI(object_getClass(obj), sel, "@16@0:8")) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
}
static BOOL HCSPage(id obj, NSInteger expected) {
    SEL sel = sel_registerName("cubePageId");
    return obj && HCSABI(object_getClass(obj), sel, "q16@0:8") &&
        ((NSInteger (*)(id, SEL))objc_msgSend)(obj, sel) == expected;
}
static BOOL HCSExact(id obj, NSString *name) {
    Class cls = NSClassFromString(name);
    return obj && cls && object_getClass(obj) == cls;
}
static BOOL HCSUnder(UIView *view, UIView *top) {
    return top && [view isDescendantOfView:top];
}
static BOOL HCSEditRoleValid(UIView *top, UIView *edit) {
    // Native editBtn may join rightButtons. An empty protected list is valid.
    return ks999_homeChannelProtectedRight(top, edit, HCSGet(top, @"viewItems"),
        HCSGet(top, @"leftButtons"), HCSGet(top, @"rightButtons")) != nil;
}
// Loaded/offscreen ownership is sufficient for RETURN, never for fresh hiding.
static BOOL HCSOwner(UIView *top, UIViewController **outBox, UIViewController **outRoot, id *outConfig) {
    if (!HCSExact(top, @"KSCubeRFTopBarView")) return NO;
    id box = HCSGet(top, @"boxVC");
    if (!HCSExact(box, @"KSCubeBoxViewController") || ![box isKindOfClass:UIViewController.class]) return NO;
    UIViewController *root = [box parentViewController];
    if (!HCSExact(root, @"KSCubeRootViewController") || !HCSPage(box, 1) || !HCSPage(root, 200) ||
        HCSGet(box, @"boxBarView") != top || ![box viewIfLoaded] || top.superview != [box viewIfLoaded]) return NO;
    id config = HCSGet(box, @"cubeBoxPageConfig");
    if (!config || HCSGet(box, @"cubePageConfig") != config) return NO;
    *outBox = box; *outRoot = root; *outConfig = config;
    return YES;
}
static KS999HCSortState *HCSState(UIView *top) {
    KS999HCSortState *s = [HCSStates objectForKey:top];
    if (!s) { s = [KS999HCSortState new]; s.top = top; [HCSStates setObject:s forKey:top]; }
    return s;
}
static BOOL HCSLease(KS999HCSortState *s) {
    UIView *top = s.top, *edit = s.edit, *parent = s.parent;
    UIViewController *box = nil, *root = nil; id config = nil;
    return top && edit && parent && edit.superview == parent && HCSUnder(edit, top) &&
        HCSGet(top, @"editBtn") == edit && HCSEditRoleValid(top, edit) &&
        HCSOwner(top, &box, &root, &config) && box == s.box && root == s.root && config == s.config;
}
static void HCSLose(KS999HCSortState *s) { s.owned = NO; s.blocked = YES; }
static void HCSEnhance(KS999HCSortState *s, void (^work)(void)) {
    KS999HCSortExceptionScope *scope = [KS999HCSortExceptionScope new];
    scope.previous = (__bridge id)HCSExceptionScopes;
    HCSExceptionScopes = (__bridge void *)scope;
    @try { work(); }
    @catch (NSException *e) {
        HCSLose(s);
        if (scope.nativeException == e) @throw;
        // Only enhancement-origin failures remain fail-open.
    } @finally {
        HCSExceptionScopes = (__bridge void *)scope.previous;
        scope.nativeException = nil;
    }
}
static BOOL HCSCurrent(KS999HCSortState *s, NSUInteger revision) { return s.revision == revision; }

static void HCSReturn(KS999HCSortState *s, NSUInteger revision) {
    if (!s.owned) return;
    BOOL valid = HCSLease(s);
    if (!HCSCurrent(s, revision)) return;
    UIView *edit = s.edit;
    BOOL applied = edit && edit.hidden;
    if (!HCSCurrent(s, revision)) return;
    if (!valid || !applied) { HCSLose(s); return; }
    BOOL baseline = s.baseline;
    // Retire BEFORE dispatch: a setter callback cannot inherit this write token.
    s.owned = NO;
    edit.hidden = baseline;
    // No post-set ownership claim: synchronous reentry may have changed revision.
}

static void HCSPass(KS999HCSortState *s, NSUInteger revision, BOOL nativeTop) {
    BOOL enabled = ks999_isHomeChannelSortHidden(); // Always latest, never notification payload.
    if (!HCSCurrent(s, revision)) return;
    if (s.owned) {
        BOOL valid = HCSLease(s); UIView *edit = s.edit;
        BOOL applied = edit && edit.hidden;
        if (!HCSCurrent(s, revision)) return;
        if (!valid || !applied) { HCSLose(s); return; }
        if (!enabled) HCSReturn(s, revision);
        return;
    }
    if (!enabled || s.blocked) return; // Default OFF performs zero UIKit writes.
    UIView *top = s.top;
    UIViewController *box = nil, *root = nil; id config = nil;
    if (!HCSOwner(top, &box, &root, &config)) return;
    UIView *edit = HCSGet(top, @"editBtn");
    UIWindow *window = top.window;
    if (![edit isKindOfClass:UIView.class] || !edit.superview || !HCSUnder(edit, top) ||
        !HCSEditRoleValid(top, edit) || !window || box.viewIfLoaded.window != window ||
        root.viewIfLoaded.window != window) return;
    // Selection remains mandatory for ordinary sync/settle/tail work. Only a
    // completed native top callback may prepare the SAME known home on attach.
    // This permission is stack-local, never retained or passed to a tail turn.
    BOOL selected = HCSGet(root, @"selectedVC") == box;
    if (!selected) {
        if (!nativeTop || ks999_homeChannelRoot() != root || ks999_boundHomeChannelBox(root) != box ||
            window.hidden || window.alpha <= 0.01 || root.isBeingDismissed || box.isBeingDismissed ||
            !ks999_canPresentAttachedHomeChannel(top)) return;
        if (@available(iOS 13.0, *))
            if (!window.windowScene ||
                window.windowScene.activationState != UISceneActivationStateForegroundActive) return;
    }
    BOOL baseline = edit.hidden;
    if (!HCSCurrent(s, revision) || baseline || !ks999_isHomeChannelSortHidden()) return;
    s.edit = edit; s.parent = edit.superview; s.box = box; s.root = root; s.config = config; s.baseline = baseline;
    BOOL valid = HCSLease(s);
    if (!HCSCurrent(s, revision) || !valid) return;
    // Publish the cleanup lease BEFORE mutation. Reentrant refresh only queues a
    // NEW revision; the old stack cannot reacquire authority after setHidden:.
    HCSCurrentTop = top;
    s.owned = YES;
    edit.hidden = YES;
}

// At most one synchronous tail pass; no timers, polling or queued stale values.
static void HCSTail(KS999HCSortState *s) {
    if (!s.pending) return;
    s.pending = NO; s.depth++;
    @try { HCSEnhance(s, ^{ HCSPass(s, s.revision, NO); }); }
    @finally { s.depth--; }
    // A last OFF delivered by the tail setter still gets one cleanup-only turn.
    if (s.pending && !ks999_isHomeChannelSortHidden() && s.owned) {
        s.pending = NO; s.depth++;
        @try { HCSEnhance(s, ^{ HCSReturn(s, s.revision); }); }
        @finally { s.depth--; }
    }
}
// The selected root and the native top hooks share one writer. Never rebase
// blocked state just because a preference notification arrived.
void ks999_syncHomeChannelSort(UIView *top) {
    if (!NSThread.isMainThread || !HCSInstalled) return;
    if (!HCSExact(top, @"KSCubeRFTopBarView")) return;
    HCSCurrentTop = top;
    KS999HCSortState *s = HCSState(top);
    NSUInteger revision = ++s.revision;
    if (s.depth) { s.pending = YES; return; }
    s.depth++;
    @try { HCSEnhance(s, ^{ HCSPass(s, revision, NO); }); }
    @finally { s.depth--; }
    HCSTail(s);
}
// A complete outer native transaction, not an old enhancement revision, is the
// authority to reacquire. Nested orig calls/restore callbacks have all returned.
static void HCSCompleteNative(KS999HCSortState *s, BOOL nativeTop) {
    NSUInteger revision = ++s.revision;
    UIView *top = s.top;
    UIViewController *box = nil, *root = nil; id config = nil;
    BOOL valid = HCSOwner(top, &box, &root, &config);
    UIView *edit = HCSGet(top, @"editBtn");
    valid = valid && [edit isKindOfClass:UIView.class] && edit.superview &&
        HCSUnder(edit, top) && HCSEditRoleValid(top, edit);
    if (!HCSCurrent(s, revision)) { s.pending = YES; return; }
    if (!valid) { HCSLose(s); return; }
    HCSCurrentTop = top;
    s.blocked = NO; s.pending = NO;
    HCSPass(s, revision, nativeTop); // Re-read current baseline, selection and latest pref.
}
void ks999_homeChannelSortSelectionDidSettle(UIView *top) {
    if (!NSThread.isMainThread || !HCSInstalled || !HCSExact(top, @"KSCubeRFTopBarView")) return;
    UIViewController *box = nil, *root = nil; id config = nil;
    if (!HCSOwner(top, &box, &root, &config) || HCSGet(root, @"selectedVC") != box ||
        !top.window || box.viewIfLoaded.window != top.window || root.viewIfLoaded.window != top.window ||
        top.window.hidden || top.window.alpha <= 0.01 || root.isBeingDismissed || box.isBeingDismissed ||
        root.transitionCoordinator || box.transitionCoordinator) return;
    if (@available(iOS 13.0, *))
        if (top.window.windowScene.activationState != UISceneActivationStateForegroundActive) return;
    KS999HCSortState *s = HCSState(top);
    if (s.depth) { ++s.revision; s.pending = YES; return; }
    if (s.top != top || (s.owned && (s.root != root || s.box != box || s.config != config))) {
        HCSLose(s); return;
    }
    s.depth++;
    @try { HCSEnhance(s, ^{ HCSCompleteNative(s, NO); }); }
    @finally { s.depth--; }
    HCSTail(s);
}
static void HCSWrap(id self, SEL cmd, HCSNative orig) {
    if (!NSThread.isMainThread || !HCSExact(self, @"KSCubeRFTopBarView")) { HCSCallNative(self, cmd, orig); return; }
    KS999HCSortState *s = HCSState(self);
    NSUInteger revision = ++s.revision;
    if (s.depth) {
        // Mutation-triggered native work only retires old rights. Only a full
        // outer native transaction below may establish a fresh completion.
        HCSLose(s); s.pending = YES;
        HCSCallNative(self, cmd, orig);
        return;
    }
    s.depth++;
    @try {
        // Release our own horizontal delta before native code calculates its layout.
        ks999_syncHomeChannelCenter(self, NO);
        HCSEnhance(s, ^{ HCSReturn(s, revision); });
        if (s.owned) HCSLose(s);
        HCSCallNative(self, cmd, orig);
        HCSEnhance(s, ^{ HCSCompleteNative(s, YES); });
    } @finally { s.depth--; }
    HCSTail(s);
    ks999_homeChannelTopDidChange(self);
}
static void HCSEdit(id self, SEL cmd) { HCSWrap(self, cmd, HCSOrigEdit); }
static void HCSChildren(id self, SEL cmd) { HCSWrap(self, cmd, HCSOrigChildren); }
static void HCSWindow(id self, SEL cmd) { HCSWrap(self, cmd, HCSOrigWindow); }

void ks999_refreshHomeChannelSorts(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ ks999_refreshHomeChannelSorts(); }); return;
    }
    if (!HCSInstalled) return;
    // Also permit OFF to release a previously owned offscreen button.
    UIView *top = HCSCurrentTop;
    if (top) ks999_syncHomeChannelSort(top);
}
BOOL ks999_installHomeChannelSortHooks(void) {
    if (!NSThread.isMainThread) return NO;
    if (HCSInstalled) return YES;
    Class top = NSClassFromString(@"KSCubeRFTopBarView");
    const char *names[] = {"updateEditButtonShowIfNeeded", "cubeBoxPageConfigChildrenUpdate", "didMoveToWindow"};
    // Whole-group ABI gate before the first hook; never patch UIView globally.
    for (NSUInteger i = 0; i < 3; ++i)
        if (!HCSABI(top, sel_registerName(names[i]), "v16@0:8")) return NO;
    for (NSString *name in @[@"boxVC", @"editBtn", @"viewItems", @"leftButtons", @"rightButtons"])
        if (!HCSABI(top, NSSelectorFromString(name), "@16@0:8")) return NO;
    HCSStates = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality
                                     valueOptions:NSPointerFunctionsStrongMemory];
    MSHookMessageEx(top, sel_registerName(names[0]), (IMP)HCSEdit, (IMP *)&HCSOrigEdit);
    MSHookMessageEx(top, sel_registerName(names[1]), (IMP)HCSChildren, (IMP *)&HCSOrigChildren);
    MSHookMessageEx(top, sel_registerName(names[2]), (IMP)HCSWindow, (IMP *)&HCSOrigWindow);
    HCSInstalled = YES;
    HCSObserver = [NSNotificationCenter.defaultCenter addObserverForName:KS999HomeChannelPreferencesDidChangeNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            ks999_refreshHomeChannelSorts(); // Re-read latest pref on main, not captured state.
        }];
    return YES;
}
