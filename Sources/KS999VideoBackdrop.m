#import "KS999VideoBackdrop.h"
#import "KS999Config.h"
#import "KS999VideoBackdropPolicy.h"
#import <objc/runtime.h>

// The native fake-input container paints an opaque black backdrop over the
// video page. While scrubbing, native hides the fake input and that black
// backdrop is exposed. Clear only that backdrop for the hide transition, then
// give the recorded native color back when the input returns or the switch is
// turned off. No layout, text, alpha or hidden writes are made here.

@interface KS999VideoBackdropState : NSObject
@property (nonatomic, weak) UIView *backdrop;
@property (nonatomic, strong) UIColor *nativeColor;
@property (nonatomic) BOOL ownsClear;
@property (nonatomic) BOOL updating;
@end
@implementation KS999VideoBackdropState
@end

static NSMapTable<UIView *, KS999VideoBackdropState *> *ks999_videoBackdrops;

static Class ks999_videoBackdropClass(const char *name) { return objc_lookUpClass(name); }
static BOOL ks999_videoBackdropIsClass(id value, const char *name) {
    Class cls = ks999_videoBackdropClass(name);
    return value && cls && [value isKindOfClass:cls];
}
static BOOL ks999_videoBackdropColorClear(UIColor *color) {
    return color == UIColor.clearColor || [color isEqual:UIColor.clearColor];
}
static BOOL ks999_videoBackdropNear(CGFloat a, CGFloat b) { return fabs(a - b) <= 2.0; }
static BOOL ks999_videoBackdropVisible(UIView *view, UIWindow *window) {
    if (!view || !window || view.window != window) return NO;
    for (UIView *v = view; v; v = v.superview) {
        if (v.hidden || v.alpha <= .01) return NO;
        if (v == window) return YES;
    }
    return NO;
}
static BOOL ks999_videoBackdropDark(UIColor *color) {
    if (!color) return NO;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) {
        CGColorRef cg = color.CGColor;
        const CGFloat *parts = cg ? CGColorGetComponents(cg) : NULL;
        size_t count = cg ? CGColorGetNumberOfComponents(cg) : 0;
        if (!parts || count < 3) return NO;
        r = parts[0]; g = parts[1]; b = parts[2]; a = count > 3 ? parts[3] : 1;
    }
    return a > .5 && r <= .03 && g <= .03 && b <= .03;
}
static BOOL ks999_videoBackdropProgressFits(UIView *overlay, UIView *progress);

static UIView *ks999_videoBackdropProgress(UIView *overlay) {
    if (!overlay) return nil;
    /* Some pages host more than one progress view; only the one glued to the
     * bottom strip identifies this overlay. Ambiguous fits still fail closed. */
    UIView *match = nil;
    for (UIView *child in overlay.subviews) {
        if (!ks999_videoBackdropIsClass(child, "KSGRMPlayProgressView")) continue;
        if (!ks999_videoBackdropProgressFits(overlay, child)) continue;
        if (match) return nil;
        match = child;
    }
    return match;
}
static BOOL ks999_videoBackdropProgressFits(UIView *overlay, UIView *progress) {
    if (!overlay || !progress || !ks999_videoBackdropVisible(progress, overlay.window)) return NO;
    CGRect area = progress.frame, parent = overlay.bounds;
    return ks999_videoBackdropNear(CGRectGetWidth(area), CGRectGetWidth(parent)) &&
        ks999_videoBackdropNear(CGRectGetMaxY(area), CGRectGetMaxY(parent)) &&
        CGRectGetHeight(area) > 2 && CGRectGetHeight(area) < 40;
}
static BOOL ks999_videoBackdropPageVisible(UIView *overlay) {
    UIView *page = overlay.superview;
    if (!page || page.window == nil) return NO;
    /* The fake-input container plus the exact bottom progress strip is already
     * the video-page shape; do not restrict the fix to the home tab and the
     * featured tab. Any live view controller of such a page participates. */
    UIViewController *controller = nil;
    for (UIResponder *r = page.nextResponder; r; r = r.nextResponder) {
        if ([r isKindOfClass:UIViewController.class]) { controller = (UIViewController *)r; break; }
    }
    if (!controller) return NO;
    return ks999_videoBackdropVisible(page, page.window);
}
static BOOL ks999_videoBackdropFacts(UIView *container, BOOL hidden, KS999VideoBackdropFacts *out) {
    if (!out || !container) return NO;
    KS999VideoBackdropFacts f = {0};
    f.enabled = ks999_isBottomBarTransparentEnabled();
    f.exactContainer = object_getClass(container) == ks999_videoBackdropClass("KSCommentFakeInputViewContainer");
    UIView *backdrop = container.superview;
    UIView *overlay = backdrop.superview;
    f.darkBackdrop = backdrop && ks999_videoBackdropDark(backdrop.backgroundColor);
    /* Class names of the overlay differ between video surfaces (KSUnhittableView,
     * detail page overlays); the bottom progress strip plus the black backdrop
     * are the stable shape, so the class check was removed. */
    f.overlayProgress = ks999_videoBackdropProgressFits(
        overlay, ks999_videoBackdropProgress(overlay));
    f.visiblePage = ks999_videoBackdropPageVisible(overlay);
    f.hidden = hidden;
    *out = f;
    return YES;
}

static KS999VideoBackdropState *ks999_videoBackdropMap(UIView *container, BOOL create) {
    if (!container) return nil;
    if (!ks999_videoBackdrops) {
        if (!create) return nil;
        ks999_videoBackdrops = [NSMapTable weakToStrongObjectsMapTable];
    }
    KS999VideoBackdropState *state = [ks999_videoBackdrops objectForKey:container];
    if (!state && create) {
        state = [KS999VideoBackdropState new];
        [ks999_videoBackdrops setObject:state forKey:container];
    }
    return state;
}
static void ks999_videoBackdropForget(UIView *container, KS999VideoBackdropState *state) {
    if (state) {
        state.ownsClear = NO;
        state.nativeColor = nil;
    }
    if (container && ks999_videoBackdrops) [ks999_videoBackdrops removeObjectForKey:container];
}
static BOOL ks999_videoBackdropRestore(UIView *container, KS999VideoBackdropState *state) {
    if (!state || state.updating) return NO;
    UIView *backdrop = state.backdrop;
    KS999VideoBackdropRestoreFacts facts = {
        .ownsClear = state.ownsClear,
        .currentClear = backdrop && ks999_videoBackdropColorClear(backdrop.backgroundColor),
        .sameBackdrop = backdrop && container.superview == backdrop,
        .hasNative = state.nativeColor != nil,
    };
    if (!KS999VideoBackdropMayRestore(facts)) {
        if (state.ownsClear) ks999_videoBackdropForget(container, state);
        return NO;
    }
    state.updating = YES;
    @try { backdrop.backgroundColor = state.nativeColor; }
    @finally { state.updating = NO; }
    BOOL restored = backdrop.backgroundColor == state.nativeColor ||
        [backdrop.backgroundColor isEqual:state.nativeColor];
    if (restored) ks999_videoBackdropForget(container, state);
    return restored;
}

BOOL ks999_videoBackdropPrepare(UIView *container, BOOL hidden) {
    if (!NSThread.isMainThread || !container) return NO;
    KS999VideoBackdropFacts facts = {0};
    if (!ks999_videoBackdropFacts(container, hidden, &facts)) return NO;
    KS999VideoBackdropState *state = ks999_videoBackdropMap(container, NO);
    if (!facts.hidden) {
        ks999_videoBackdropRestore(container, state);
        return NO;
    }
    if (!KS999VideoBackdropShouldApply(facts)) return NO;
    UIView *backdrop = container.superview;
    if (ks999_videoBackdropColorClear(backdrop.backgroundColor)) return NO;
    if (!state) {
        state = ks999_videoBackdropMap(container, YES);
        state.backdrop = backdrop;
        state.nativeColor = backdrop.backgroundColor;
    }
    state.ownsClear = YES; // Track an uncertain setter before touching UIKit.
    backdrop.backgroundColor = UIColor.clearColor;
    return YES;
}

void ks999_videoBackdropDidApply(UIView *container) {
    KS999VideoBackdropState *state = ks999_videoBackdropMap(container, NO);
    if (!state || !state.ownsClear) return;
    UIView *backdrop = state.backdrop;
    if (backdrop && ks999_videoBackdropColorClear(backdrop.backgroundColor)) return;
    ks999_videoBackdropForget(container, state);
}

void ks999_refreshVideoBackdrops(void) {
    if (!NSThread.isMainThread || !ks999_videoBackdrops) return;
    for (UIView *container in ks999_videoBackdrops.keyEnumerator.allObjects) {
        @try {
            KS999VideoBackdropState *state = [ks999_videoBackdrops objectForKey:container];
            if (!state || state.updating) continue;
            UIView *backdrop = state.backdrop;
            BOOL same = backdrop && container.superview == backdrop;
            BOOL clear = backdrop && ks999_videoBackdropColorClear(backdrop.backgroundColor);
            if (!same || !clear) {
                if (state.ownsClear) ks999_videoBackdropForget(container, state);
                continue;
            }
            if (!ks999_isBottomBarTransparentEnabled() || !container.hidden || !container.window)
                ks999_videoBackdropRestore(container, state);
        } @catch (__unused NSException *exception) {
            // A failed optional restore must not block the legacy refresh chain.
        }
    }
}