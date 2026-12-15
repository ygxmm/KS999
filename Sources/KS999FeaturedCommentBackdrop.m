#import "KS999FeaturedCommentBackdrop.h"
#import "KS999Viewports.h"
#import "KS999FollowDetail.h"
#import "KS999Config.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <CoreGraphics/CoreGraphics.h>
#import <math.h>
#import <string.h>

// Revocable enhancement. One physical page owns one color lease; logical bindings
// never confer permission to restore a moved/reparented or foreign-colored page.
static char ks999_featuredBackdropKey;
static NSHashTable<UIView *> *ks999_featuredBackdropPages;
static NSUInteger ks999_featuredTransitionDepth; // cleanup deferral only, never a receiver token
static BOOL ks999_featuredCleanupPending;
static char ks999_featuredTransactionKey;

@interface KS999FeaturedCommentTransaction : NSObject
@property (nonatomic) NSUInteger depth;
@property (nonatomic) NSUInteger generation;
@property (nonatomic) BOOL target;
// Separate from color ownership. A repeated false must not cancel a valid close.
@property (nonatomic) NSUInteger openSequence;
@property (nonatomic, strong) KS999FeaturedCommentViewportClose *viewport;
@end
@implementation KS999FeaturedCommentTransaction
@end

@implementation KS999FeaturedCommentBinding
@end

@interface KS999FeaturedCommentBackdrop : NSObject
@property (nonatomic, strong) KS999FeaturedCommentBinding *binding;
// Physical resource identity deliberately separate from the replaceable binding.
@property (nonatomic, weak) UIView *page;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic, weak) UIWindow *window;
@property (nonatomic, strong) UIColor *nativeColor;
@property (nonatomic, strong) UIColor *idleColor;
@property (nonatomic, strong) UIColor *appliedColor;
@property (nonatomic) BOOL opened;
@property (nonatomic) NSUInteger captureGeneration;
@property (nonatomic) BOOL owned;
@property (nonatomic) BOOL yielded;
@end
@implementation KS999FeaturedCommentBackdrop
@end

static BOOL ks999_backdropClass(id value, const char *name) {
    Class cls = objc_lookUpClass(name);
    return cls && value && [value isKindOfClass:cls];
}
// Both colors resolve against the same physical page traits, then CoreGraphics
// converts to one extended-sRGB space (no 8-bit quantization or gamut clipping).
static BOOL ks999_backdropRGBA(UIColor *color, UITraitCollection *traits,
                               CGColorSpaceRef space, CGFloat rgba[4]) {
    if (!color || !traits || !space) return NO;
    UIColor *resolved = [color resolvedColorWithTraitCollection:traits];
    CGColorRef source = resolved.CGColor;
    CGColorSpaceRef sourceSpace = source ? CGColorGetColorSpace(source) : NULL;
    if (!sourceSpace || CGColorSpaceGetModel(sourceSpace) == kCGColorSpaceModelPattern) return NO;
    CGColorRef converted = CGColorCreateCopyByMatchingToColorSpace(space, kCGRenderingIntentDefault, source, NULL);
    if (!converted) return NO;
    CGColorSpaceRef convertedSpace = CGColorGetColorSpace(converted);
    BOOL valid = convertedSpace && CGColorSpaceGetModel(convertedSpace) == kCGColorSpaceModelRGB &&
        CGColorGetNumberOfComponents(converted) == 4;
    const CGFloat *components = valid ? CGColorGetComponents(converted) : NULL;
    valid = valid && components;
    if (valid) for (NSUInteger i = 0; i < 4; i++) {
        if (!isfinite(components[i])) { valid = NO; break; }
        rgba[i] = components[i];
    }
    CGColorRelease(converted);
    return valid;
}
static BOOL ks999_backdropColorEqual(UIView *page, UIColor *a, UIColor *b) {
    if (!page || !a || !b) return NO; // No identity/isEqual fallback for invalid colors.
    UITraitCollection *traits = page.traitCollection;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceExtendedSRGB);
    if (!space) return NO;
    CGFloat left[4] = {0}, right[4] = {0};
    BOOL equal = ks999_backdropRGBA(a, traits, space, left) && ks999_backdropRGBA(b, traits, space, right);
    CGColorSpaceRelease(space);
    // Strict absolute tolerance includes alpha; 1e-6 is far below 1/255.
    if (equal) for (NSUInteger i = 0; i < 4; i++)
        if (fabs(left[i] - right[i]) > 1e-6) { equal = NO; break; }
    return equal;
}
static BOOL ks999_backdropVisible(UIView *view, UIWindow *window) {
    if (!view || !window || view.window != window) return NO;
    for (UIView *v = view; v; v = v.superview) {
        if (v.hidden || v.alpha <= .01) return NO;
        if (v == window) return YES;
    }
    return NO;
}
static BOOL ks999_backdropUnpresented(UIViewController *vc) {
    for (UIViewController *p = vc; p; p = p.parentViewController)
        if (p.presentedViewController) return NO;
    UINavigationController *nav = vc.navigationController;
    if (nav.presentedViewController) return NO;
    UIViewController *top = nav.topViewController;
    if (top) {
        BOOL contains = NO;
        for (UIViewController *p = vc; p; p = p.parentViewController)
            if (p == top) { contains = YES; break; }
        if (!contains) return NO;
    }
    return YES;
}

// Only interfaces newly consumed by this component are checked here. Core
// viewport/media installation remains independent of this optional component.
static BOOL ks999_backdropHas(id value, NSArray<NSString *> *names) {
    if (!value) return NO;
    for (NSString *name in names) {
        Method method = class_getInstanceMethod(object_getClass(value), NSSelectorFromString(name));
        if (!method || method_getNumberOfArguments(method) != 2) return NO;
        char type[128] = {0};
        method_getArgumentType(method, 0, type, sizeof(type));
        if (strcmp(type, @encode(id))) return NO;
        method_getArgumentType(method, 1, type, sizeof(type));
        if (strcmp(type, @encode(SEL))) return NO;
        method_getReturnType(method, type, sizeof(type));
        BOOL boolean = [@[@"isVideoZoomingModeUsed", @"isInCommentVideoZoomingMode",
            @"isInZoomInCleanScreenMode", @"useDuoContentLayout", @"useAdPhotoLayout",
            @"useProfileStateLayout", @"isVideo", @"isPanoramicVideo", @"kIsAd",
            @"updatingContentLayout"] containsObject:name];
        BOOL index = [name isEqualToString:@"index"] || [name isEqualToString:@"currentIndex"];
        if (boolean) { if (strcmp(type, @encode(BOOL))) return NO; }
        else if (index) { if (strcmp(type, @encode(unsigned long long))) return NO; }
        else if (type[0] != '@' || (type[1] && type[1] != '"')) return NO;
    }
    return YES;
}
// Enhancement requires the option. Returning our still-owned dimensions only
// requires the same physical/logical resource, even after the option is off.
static KS999FeaturedCommentBinding *ks999_backdropBinding(UIViewController *controller, BOOL requireEnabled) {
    if ((requireEnabled && !ks999_isBottomBarTransparentEnabled()) ||
        !ks999_backdropClass(controller, "KSTabBarNewSlideFeedViewController")) return nil;
    KS999KwaiFollowDetail *detail = (id)controller;
    if (!ks999_backdropHas(detail, @[@"photoComponent", @"layoutConfig", @"viewModel",
            @"isVideoZoomingModeUsed", @"isInCommentVideoZoomingMode", @"isInZoomInCleanScreenMode"]) ||
        detail.isInZoomInCleanScreenMode || !ks999_backdropUnpresented(detail)) return nil;
    KS999KwaiSlideBrowse *selected = (id)detail.parentViewController;
    if (!ks999_backdropClass(selected, "KSGRTabBarFeaturedBrowseViewController") ||
        !ks999_backdropHas(selected, @[@"tableView", @"layoutConfig"])) return nil;
    // Class + actual root.selectedVC containment is the authoritative owner;
    // no extra page-ID/config constants are required by this color resource.
    KS999KwaiCubeRoot *root = nil;
    for (UIViewController *p = selected.parentViewController; p; p = p.parentViewController)
        if (ks999_backdropClass(p, "KSCubeRootViewController")) { root = (id)p; break; }
    if (!ks999_backdropHas(root, @[@"selectedVC", @"boxBarView"]) || root.selectedVC != selected) return nil;
    KS999KwaiCubeBottomBar *bar = (id)root.boxBarView;
    UIView *page = selected.viewIfLoaded, *host = detail.viewIfLoaded, *rootView = root.viewIfLoaded;
    UIWindow *window = page.window;
    if (!window || !page.superview || !ks999_backdropClass(bar, "KSCubeRFBottomBarView") ||
        !ks999_backdropHas(bar, @[@"rootVC"]) || bar.rootVC != root || bar.window != window ||
        !bar.superview || rootView.window != window || ![bar isDescendantOfView:rootView] ||
        ![page isDescendantOfView:rootView] || !ks999_backdropVisible(page, window) ||
        !ks999_backdropVisible(host, window) || !ks999_backdropUnpresented(selected)) return nil;
    // The native bar is intentionally still hidden during early close: no bar
    // visibility, host-height or isShowingComments late-state gate belongs here.
    KS999KwaiFeaturedCell *cell = (id)host.superview;
    KS999KwaiFeaturedTable *table = (id)selected.tableView;
    KS999KwaiSlideLayout *config = selected.layoutConfig;
    if (!ks999_backdropClass(host, "KSSlideEventInterceptView") ||
        !ks999_backdropClass(cell, "KSTBrowseTableViewCell") ||
        !ks999_backdropClass(table, "KSGRBrowseTableView") || cell.superview != table ||
        table.window != window || ![table isDescendantOfView:page] ||
        !ks999_backdropHas(cell, @[@"index", @"grootViewItem"]) ||
        !ks999_backdropHas(table, @[@"currentIndex", @"cellsOnTableView"]) ||
        !ks999_backdropClass(config, "KSSlideBrowseLayoutConfig") || detail.layoutConfig != config) return nil;
    id item = cell.grootViewItem;
    if (!ks999_backdropClass(item, "KSGRTabBarFeedDetailViewItem") ||
        !ks999_backdropHas(item, @[@"viewController", @"layoutConfig"]) ||
        [item viewController] != detail || [item layoutConfig] != config || cell.index != table.currentIndex) return nil;
    NSArray *cells = [table cellsOnTableView];
    if (![cells isKindOfClass:NSArray.class]) return nil;
    NSUInteger matches = 0;
    for (KS999KwaiFeaturedCell *candidate in cells)
        if (ks999_backdropClass(candidate, "KSTBrowseTableViewCell") && candidate.superview == table &&
            candidate.index == table.currentIndex) { if (candidate != cell) return nil; matches++; }
    if (matches != 1) return nil;
    KS999KwaiPhotoComponent *photo = detail.photoComponent;
    if (!ks999_backdropClass(photo, "KSTabBarFeedPhotoComponent") ||
        !ks999_backdropHas(photo, @[@"feedDetailViewController", @"viewModel", @"feed", @"view",
            @"useDuoContentLayout", @"useAdPhotoLayout", @"useProfileStateLayout"]) ||
        photo.feedDetailViewController != detail || [photo useDuoContentLayout] ||
        [photo useAdPhotoLayout] || [photo useProfileStateLayout]) return nil;
    id model = detail.viewModel;
    KS999KwaiVideoFeed *feed = photo.feed;
    UIView *media = [photo view];
    if (!ks999_backdropClass(model, "KSFeedViewModel") || !ks999_backdropHas(model, @[@"feed"]) ||
        [photo viewModel] != model || [model feed] != feed || !ks999_backdropClass(feed, "KSFeed") ||
        !ks999_backdropHas(feed, @[@"isVideo", @"isPanoramicVideo", @"kIsAd"]) ||
        !feed.isVideo || feed.isPanoramicVideo || [feed kIsAd] ||
        !media || media.superview != host || media.window != window) return nil;
    // Ordinary horizontal video is allowed; media need not fill the host.
    KS999FeaturedCommentBinding *b = [KS999FeaturedCommentBinding new];
    b.detail=detail; b.selected=selected; b.root=root; b.rootView=rootView;
    b.bar=bar; b.barParent=bar.superview; b.page=page; b.parent=page.superview;
    b.host=host; b.hostParent=host.superview; b.media=media; b.table=(id)table; b.cell=cell;
    b.photo=photo; b.config=config; b.model=model; b.feed=feed; b.window=window;
    return b;
}
static BOOL ks999_backdropSameBinding(KS999FeaturedCommentBinding *a, KS999FeaturedCommentBinding *b) {
    return a && b && a.detail == b.detail && a.selected == b.selected && a.root == b.root &&
        a.rootView == b.rootView && a.bar == b.bar && a.barParent == b.barParent &&
        a.page == b.page && a.parent == b.parent && a.host == b.host && a.hostParent == b.hostParent &&
        a.media == b.media && a.table == b.table && a.cell == b.cell && a.photo == b.photo &&
        a.config == b.config && a.model == b.model && a.feed == b.feed && a.window == b.window;
}
static BOOL ks999_backdropPut(UIView *page, UIColor *color) {
    if (!ks999_backdropColorEqual(page, color, color)) return NO;
    if (ks999_backdropColorEqual(page, page.backgroundColor, color)) return YES;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    @try { page.backgroundColor = color; }
    @finally { [CATransaction commit]; }
    return ks999_backdropColorEqual(page, page.backgroundColor, color);
}
static BOOL ks999_backdropCurrentResource(KS999FeaturedCommentBackdrop *s) {
    return s && s.page && s.parent && s.window &&
        objc_getAssociatedObject(s.page, &ks999_featuredBackdropKey) == s && s.page.superview == s.parent &&
        s.page.window == s.window;
}
static BOOL ks999_backdropOwnsResource(KS999FeaturedCommentBackdrop *s) {
    return s.owned && !s.yielded && ks999_backdropCurrentResource(s) &&
        ks999_backdropColorEqual(s.page, s.page.backgroundColor, s.appliedColor);
}
// Called only inside an eligible real pre-open idle capture. A tombstone has
// no write/restore authority: retire its refusal only on its original resource
// and a proven native baseline, never by relabeling an arbitrary foreign color.
static BOOL ks999_backdropCanRearm(KS999FeaturedCommentBackdrop *s, KS999FeaturedCommentBinding *before) {
    return s && before && s.yielded && !s.owned && !s.binding && !s.opened &&
        !s.idleColor && !s.appliedColor && s.nativeColor && ks999_backdropCurrentResource(s) &&
        s.page == before.page && s.parent == before.parent && s.window == before.window &&
        ks999_backdropColorEqual(s.page, s.page.backgroundColor, s.nativeColor);
}
static void ks999_backdropRestore(KS999FeaturedCommentBackdrop *s) {
    // Do not demand the old model: a reused logical card can still leave our
    // same-physical-page color behind. Conversely no reparented resource restore.
    if (s.owned && !ks999_backdropOwnsResource(s)) s.yielded = YES;
    if (ks999_backdropOwnsResource(s) && !ks999_backdropPut(s.page, s.nativeColor))
        s.yielded = YES; // Failed restore is not completion: retain the physical tombstone.
    s.owned = NO;
    s.appliedColor = nil;
}
static void ks999_backdropRetire(KS999FeaturedCommentBackdrop *s) {
    if (!s) return;
    ks999_backdropRestore(s);
    s.opened = NO;
    s.idleColor = nil;
    s.binding = nil;
    UIView *page = s.page;
    // Keep a weak-page tombstone after foreign mutation. Rebinding cannot
    // relabel that foreign color as a fresh baseline and seize the same page.
    if (s.yielded) return;
    if (objc_getAssociatedObject(page, &ks999_featuredBackdropKey) == s)
        objc_setAssociatedObject(page, &ks999_featuredBackdropKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [ks999_featuredBackdropPages removeObject:page];
}
static void ks999_backdropApply(KS999FeaturedCommentBackdrop *s) {
    if (!s || s.yielded || !s.idleColor || s.opened) return;
    UIColor *current = s.page.backgroundColor;
    if (!ks999_backdropCurrentResource(s) || (s.owned && !ks999_backdropOwnsResource(s)) ||
        (!s.owned && !ks999_backdropColorEqual(s.page, current, s.nativeColor))) {
        s.yielded = YES; s.owned = NO; s.appliedColor = nil; return;
    }
    if (ks999_backdropColorEqual(s.page, current, s.idleColor)) return;
    if (!ks999_backdropPut(s.page, s.idleColor)) {
        s.yielded = YES; s.owned = NO; s.appliedColor = nil; return;
    }
    s.appliedColor = s.page.backgroundColor;
    s.owned = ks999_backdropColorEqual(s.page, s.appliedColor, s.idleColor);
    if (!s.owned) s.yielded = YES;
}

static void ks999_backdropFinishTransition(UIViewController *controller, KS999FeaturedCommentTransaction *transaction,
                                          KS999FeaturedCommentBinding *entryBinding) {
    if (!transaction.depth) {
        // Only this receiver's outermost native return is settled. An inner
        // close may have committed before outer native code finally opens.
        KS999FeaturedCommentBinding *settled = ks999_backdropBinding(controller, YES);
        KS999FeaturedCommentBackdrop *s = settled ? objc_getAssociatedObject(settled.page, &ks999_featuredBackdropKey) : nil;
        if (ks999_backdropSameBinding(entryBinding, settled) &&
            ks999_backdropSameBinding(s.binding, settled) && [settled.detail isVideoZoomingModeUsed]) {
            // Same writer/lease restoration enforces page-parent-window and
            // semantic applied-color permissions; it never restores foreign UI.
            ks999_backdropRestore(s);
            if (!s.yielded && s.idleColor && ks999_backdropColorEqual(s.page, s.page.backgroundColor, s.nativeColor))
                s.opened = YES; // retain verified idle for the next real close
        }
    }
    ks999_featuredTransitionDepth--;
    if (!ks999_featuredTransitionDepth && ks999_featuredCleanupPending) {
        ks999_featuredCleanupPending = NO;
        ks999_refreshFeaturedCommentBackdrops();
    }
}

void ks999_runFeaturedCommentTransition(UIViewController *controller, BOOL zooming, dispatch_block_t nativeUpdate) {
    if (!NSThread.isMainThread || !controller) {
        if (nativeUpdate) nativeUpdate();
        return;
    }
    KS999FeaturedCommentTransaction *transaction = objc_getAssociatedObject(controller, &ks999_featuredTransactionKey);
    if (!transaction) {
        transaction = [KS999FeaturedCommentTransaction new];
        objc_setAssociatedObject(controller, &ks999_featuredTransactionKey, transaction, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    const BOOL duplicate = transaction.depth && transaction.target == zooming;
    const BOOL previousTarget = transaction.target;
    if (!duplicate) transaction.generation++;
    const NSUInteger generation = transaction.generation;
    transaction.depth++;
    transaction.target = zooming;
    ks999_featuredTransitionDepth++;
    KS999FeaturedCommentBinding *entryBinding = nil;
    BOOL nativeCompleted = NO;
    @try {
        // Same receiver + same requested value is idempotent even before native
        // true is observable. Other receivers keep independent transactions.
        if (duplicate) { if (nativeUpdate) nativeUpdate(); return; }
        KS999FeaturedCommentBinding *before = ks999_backdropBinding(controller, YES);
        entryBinding = before;
        KS999FeaturedCommentBackdrop *s = before ? objc_getAssociatedObject(before.page, &ks999_featuredBackdropKey) : nil;
        // Freeze entry identity/association and emptiness BEFORE any retirement.
        // Pre-cleanup may clear an old capture but cannot grant this call rearm rights.
        KS999FeaturedCommentBackdrop *const entryState = s;
        const BOOL emptyTombstone = s && s.yielded && !s.owned && !s.binding && !s.opened &&
            !s.idleColor && !s.appliedColor &&
            objc_getAssociatedObject(before.page, &ks999_featuredBackdropKey) == s;
        for (UIView *page in ks999_featuredBackdropPages.allObjects) {
            KS999FeaturedCommentBackdrop *old = objc_getAssociatedObject(page, &ks999_featuredBackdropKey);
            if (old.binding.detail == controller && !ks999_backdropSameBinding(old.binding, before))
                ks999_backdropRetire(old);
        }
        if (s && !ks999_backdropSameBinding(s.binding, before)) {
            ks999_backdropRetire(s);
            s = objc_getAssociatedObject(before.page, &ks999_featuredBackdropKey);
        }
        BOOL wasZooming = before && [before.detail isVideoZoomingModeUsed];
        if (zooming) {
            // A real new open invalidates the previous close, even if native
            // later refuses it. Duplicates were handled above, before this point.
            const NSUInteger sequence = ++transaction.openSequence;
            transaction.viewport = nil;
            if (before && !wasZooming && !before.detail.isInCommentVideoZoomingMode &&
                ks999_backdropHas(before.detail, @[@"updatingContentLayout"]) && !before.detail.updatingContentLayout) {
                __weak KS999FeaturedCommentTransaction *weakTransaction = transaction;
                __weak UIViewController *weakController = controller;
                transaction.viewport = ks999_captureFeaturedCommentViewport(before, ^BOOL{
                    KS999FeaturedCommentTransaction *current = weakTransaction;
                    UIViewController *receiver = weakController;
                    return current && receiver && current.openSequence == sequence &&
                        ks999_backdropSameBinding(before, ks999_backdropBinding(receiver, NO));
                });
            }
        }
        BOOL captured = NO;
        if (zooming && before) {
            // Always restore our page lease before native open; never change the
            // host. Only the capture branch requires stable native idle layout.
            if (s.owned && !ks999_backdropOwnsResource(s)) s.yielded = YES;
            ks999_backdropRestore(s);
            if (!wasZooming && !s.opened &&
                ![before.detail isInCommentVideoZoomingMode] &&
                ks999_backdropHas(before.detail, @[@"updatingContentLayout"]) &&
                ![before.detail updatingContentLayout]) {
                UIColor *idle = before.host.backgroundColor;
                if (idle) {
                    // Rearming itself writes no UI and preserves the stored native
                    // baseline. Only this verified current binding gets a NEW idle.
                    if (ks999_backdropColorEqual(before.page, idle, idle)) {
                        if (s == entryState && emptyTombstone && ks999_backdropCanRearm(s, before)) {
                            s.binding=before; s.yielded=NO;
                        }
                        if (!s.yielded) {
                            if (!s) {
                                s = [KS999FeaturedCommentBackdrop new];
                                s.binding=before; s.page=before.page; s.parent=before.parent; s.window=before.window;
                                s.nativeColor=before.page.backgroundColor;
                                objc_setAssociatedObject(before.page, &ks999_featuredBackdropKey, s, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                                if (!ks999_featuredBackdropPages) ks999_featuredBackdropPages=[NSHashTable weakObjectsHashTable];
                                [ks999_featuredBackdropPages addObject:before.page];
                            }
                            if (ks999_backdropColorEqual(before.page, before.page.backgroundColor, s.nativeColor)) {
                                s.idleColor=idle; s.opened=YES; s.captureGeneration=generation; captured=YES;
                            } else s.yielded=YES;
                        }
                    }
                }
            }
        }
        if (nativeUpdate) nativeUpdate();
        nativeCompleted = YES;
        KS999FeaturedCommentBinding *after = ks999_backdropBinding(controller, YES);
        if (zooming && generation == transaction.generation && ![after.detail isVideoZoomingModeUsed]) {
            transaction.openSequence++;
            transaction.viewport = nil;
        }
        if (!s) return; // A missing color capture does not disable viewport cleanup.
        if (generation != transaction.generation) {
            // Opposite-value reentry supersedes this callback, not another
            // receiver or an idempotent duplicate. Never retire a newer record.
            if (captured && s.captureGeneration == generation && s.opened &&
                ks999_backdropSameBinding(s.binding, after) && ![after.detail isVideoZoomingModeUsed]) {
                s.opened=NO; s.idleColor=nil;
            }
            ks999_featuredCleanupPending = YES;
            return;
        }
        if (!ks999_backdropSameBinding(s.binding, after) || !ks999_backdropSameBinding(before, after)) {
            ks999_backdropRetire(s); return;
        }
        // Native may refuse true. Roll back only the capture made by this
        // transaction, so the next successful open samples its own idle color.
        if (zooming && captured && ![after.detail isVideoZoomingModeUsed] && s.captureGeneration == generation) {
            s.opened=NO; s.idleColor=nil;
        }
        if (!zooming && wasZooming && s.opened && ![after.detail isVideoZoomingModeUsed]) {
            s.opened=NO;
            // Early close is not gated on layout-busy, bar visibility or the
            // comments-showing late state, nor on media filling the host.
            ks999_backdropApply(s);
        }
    } @finally {
        transaction.depth--;
        transaction.target = previousTarget;
        @try { ks999_backdropFinishTransition(controller, transaction, entryBinding); }
        @finally {
            // Only the settled outer native return may repair the viewport.
            // Repeated false does not invalidate it; a new true changes sequence.
            if (!transaction.depth) {
                if (!nativeCompleted) {
                    transaction.openSequence++;
                    transaction.viewport = nil;
                } else ks999_finishFeaturedCommentViewportClose(transaction.viewport);
            }
        }
    }
}

void ks999_refreshFeaturedCommentBackdrops(void) {
    if (!NSThread.isMainThread) return;
    if (ks999_featuredTransitionDepth) { ks999_featuredCleanupPending = YES; return; }
    for (UIView *page in ks999_featuredBackdropPages.allObjects) {
        KS999FeaturedCommentBackdrop *s = objc_getAssociatedObject(page, &ks999_featuredBackdropKey);
        KS999FeaturedCommentBinding *current = ks999_backdropBinding(s.binding.detail, YES);
        // Final actual selected/nav/window/binding ownership decides exit, not
        // a transient browse viewDidDisappear notification during comments.
        if (!ks999_backdropSameBinding(s.binding, current)) { ks999_backdropRetire(s); continue; }
        if (s.owned && !ks999_backdropOwnsResource(s)) {
            s.yielded=YES; s.owned=NO; s.appliedColor=nil;
        }
        // Never sample host, reapply a yielded lease, or release on model height.
    }
}
void ks999_retireFeaturedCommentBackdrop(UIViewController *controller) {
    (void)controller;
    // A disappearance asks the same single reconciler to verify real exit.
    // Inside native transactions the request is retained until outermost finally.
    ks999_refreshFeaturedCommentBackdrops();
}
