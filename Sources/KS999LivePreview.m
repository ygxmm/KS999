#import "KS999LivePreview.h"
#import "KS999LivePreviewPolicy.h"
#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>

// 只在本次控件事务内关闭隐式与 UIView 布局动画，不更改全局动画开关。
static void ks999_commitLiveControls(dispatch_block_t changes) {
    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        @try { changes(); }
        @finally { [CATransaction commit]; }
    }];
}

static char ks999_liveControlKey;
static NSHashTable<UIViewController *> *ks999_livePreviews;

@interface KS999LiveControlAnchor : NSObject
@property (nonatomic, weak) id layout;
@property (nonatomic, weak) NSLayoutConstraint *constraint;
@property (nonatomic, weak) id feed;
@property (nonatomic, weak) UIViewController *embed;
@property (nonatomic) CGFloat nativeConstant;
@property (nonatomic) CGFloat appliedConstant;
@end
@implementation KS999LiveControlAnchor
@end

static BOOL ks999_liveClass(id object, const char *name) {
    Class cls = objc_lookUpClass(name);
    return cls && [object isKindOfClass:cls];
}

static BOOL ks999_liveNear(CGFloat a, CGFloat b) {
    return isfinite(a) && isfinite(b) && fabs(a - b) <= 2;
}

void ks999_restoreLivePreviewControls(UIViewController *preview) {
    if (!NSThread.isMainThread || !preview) return;
    KS999LiveControlAnchor *state = objc_getAssociatedObject(preview, &ks999_liveControlKey);
    if (!state) return;
    NSLayoutConstraint *constraint = state.constraint;
    objc_setAssociatedObject(preview, &ks999_liveControlKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // 原生或其他写入者已接管时，不把旧值盖回去。
    if (constraint && constraint.constant == state.appliedConstant)
        ks999_commitLiveControls(^{ constraint.constant = state.nativeConstant; });
}

static NSLayoutConstraint *ks999_liveBottomAnchor(KS999KwaiLivePreview *preview, CGFloat *height, CGFloat *guideTop) {
    UIViewController *embed = preview.parentViewController;
    UIView *host = embed.viewIfLoaded;
    UIView *root = preview.viewIfLoaded;
    if (!ks999_liveClass(embed, "KSTEmbedLiveViewController") ||
        !ks999_liveClass(root, "KSLivePreviewRootView") || root.nextResponder != preview ||
        root.superview != host || !root.window || root.window != host.window ||
        !CGAffineTransformIsIdentity(root.transform) ||
        !ks999_liveNear(CGRectGetMinX(root.frame), 0) || !ks999_liveNear(CGRectGetMinY(root.frame), 0) ||
        !ks999_liveNear(root.bounds.size.width, host.bounds.size.width) ||
        !ks999_liveNear(root.bounds.size.height, host.bounds.size.height)) return nil;
    KS999KwaiLivePreviewV2Layout *layout = preview.layout;
    if (!ks999_liveClass(layout, "KSLivePreviewV2ViewLayout")) return nil;
    SEL selectors[] = {@selector(container), @selector(innerContentView), @selector(bottomContainerView), @selector(realContentView)};
    for (NSUInteger i = 0; i < sizeof(selectors) / sizeof(SEL); i++) {
        if (![layout respondsToSelector:selectors[i]]) return nil;
    }
    UIView *container = [layout container];
    UIView *inner = [layout innerContentView];
    UIView *bottom = [layout bottomContainerView];
    if (!ks999_liveClass(container, "KSLivePreviewContainerView") || preview.removableContainerView != container ||
        container.superview != root || !ks999_liveClass(inner, "KSUnhittableView") ||
        inner.superview != container || [layout realContentView] != inner ||
        ![bottom isKindOfClass:UIView.class] || bottom.superview != inner ||
        container.window != root.window || inner.window != root.window || bottom.window != root.window ||
        !CGAffineTransformIsIdentity(container.transform) || !CGAffineTransformIsIdentity(inner.transform) ||
        !CGAffineTransformIsIdentity(bottom.transform) ||
        !ks999_liveNear(inner.bounds.size.width, host.bounds.size.width) ||
        !ks999_liveNear(inner.bounds.size.height, host.bounds.size.height)) return nil;
    NSLayoutConstraint *anchor = nil;
    UILayoutGuide *guide = nil;
    for (NSLayoutConstraint *c in inner.constraints) {
        if (!c.active || c.firstItem != bottom || c.firstAttribute != NSLayoutAttributeBottom ||
            c.secondAttribute != NSLayoutAttributeTop || c.relation != NSLayoutRelationEqual || c.multiplier != 1 ||
            ![c.secondItem isKindOfClass:UILayoutGuide.class]) continue;
        UILayoutGuide *candidate = c.secondItem;
        if (candidate.owningView != inner || anchor) return nil;
        anchor = c;
        guide = candidate;
    }
    if (!anchor) return nil;
    NSLayoutConstraint *bottomPin = nil, *guideHeight = nil;
    KS999LiveControlAnchor *state = objc_getAssociatedObject(preview, &ks999_liveControlKey);
    for (NSLayoutConstraint *c in inner.constraints) {
        if (!c.active || c.firstItem != guide || c.relation != NSLayoutRelationEqual || c.multiplier != 1) continue;
        if (c.firstAttribute == NSLayoutAttributeBottom && c.secondItem == inner &&
            c.secondAttribute == NSLayoutAttributeBottom) {
            if (bottomPin) return nil;
            bottomPin = c;
        }
        if (c.firstAttribute == NSLayoutAttributeHeight && !c.secondItem && c.secondAttribute == NSLayoutAttributeNotAnAttribute) {
            if (guideHeight) return nil;
            guideHeight = c;
        }
    }
    if (!bottomPin || !guideHeight || !isfinite(guideHeight.constant) || guideHeight.constant < 0 ||
        guideHeight.constant > inner.bounds.size.height) return nil;
    const CGFloat currentPin = bottomPin.constant;
    const BOOL ownsPin = state.layout == layout && state.constraint == bottomPin && currentPin == state.appliedConstant;
    const CGFloat nativePin = ownsPin ? state.nativeConstant : currentPin;
    if (!isfinite(nativePin) || nativePin > .5 || !isfinite(anchor.constant) || anchor.constant > .5) return nil;
    *height = inner.bounds.size.height;
    // 按归还前的原生导轨计算，重复布局不能把自己补过的空间算成原生预留。
    *guideTop = *height + nativePin - guideHeight.constant;
    return bottomPin;
}

void ks999_updateLivePreviewControls(UIViewController *controller) {
    if (!NSThread.isMainThread || !ks999_liveClass(controller, "KSLivePreviewViewController")) return;
    KS999KwaiLivePreview *preview = (KS999KwaiLivePreview *)controller;
    if (!ks999_livePreviews) ks999_livePreviews = [NSHashTable weakObjectsHashTable];
    [ks999_livePreviews addObject:preview];
    UIViewController *embed = preview.parentViewController;
    id feed = [embed respondsToSelector:@selector(liveFeed)] ? [embed liveFeed] : nil;
    KS999LiveControlAnchor *state = objc_getAssociatedObject(preview, &ks999_liveControlKey);
    if (state && (state.embed != embed || state.feed != feed)) {
        ks999_restoreLivePreviewControls(preview);
        state = nil;
    }
    // 滑入前准备同表相邻卡，而不是在停稳后才把可见 UI 抬高。
    CGFloat extension = ks999_livePreviewViewportExtensionForHost(embed.viewIfLoaded);
    CGFloat height = 0, guideTop = 0;
    NSLayoutConstraint *constraint = extension > 2 ? ks999_liveBottomAnchor(preview, &height, &guideTop) : nil;
    if (state && (!constraint || state.constraint != constraint || state.layout != preview.layout)) {
        ks999_restoreLivePreviewControls(preview);
        state = nil;
    }
    if (!constraint) return;
    const CGFloat current = constraint.constant;
    const CGFloat native = state && current == state.appliedConstant ? state.nativeConstant : current;
    const CGFloat target = ks999_liveControlAnchorConstant(native, extension, height, guideTop);
    if (target == native) { ks999_restoreLivePreviewControls(preview); return; }
    if (!state) {
        state = [KS999LiveControlAnchor new];
        state.layout = preview.layout;
        state.constraint = constraint;
        state.feed = feed;
        state.embed = embed;
        objc_setAssociatedObject(preview, &ks999_liveControlKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    state.nativeConstant = native;
    state.appliedConstant = target;
    if (current != target) ks999_commitLiveControls(^{ constraint.constant = target; });
}

void ks999_refreshLivePreviewControls(void) {
    if (!NSThread.isMainThread) return;
    for (UIViewController *preview in ks999_livePreviews.allObjects) ks999_updateLivePreviewControls(preview);
}

void ks999_runLivePreviewLayout(id layout, dispatch_block_t nativeLayout) {
    if (!NSThread.isMainThread || !ks999_liveClass(layout, "KSLivePreviewV2ViewLayout")) { nativeLayout(); return; }
    UIView *container = [(KS999KwaiLivePreviewV2Layout *)layout container];
    UIView *root = container.superview;
    KS999KwaiLivePreview *preview = (KS999KwaiLivePreview *)root.nextResponder;
    if (!ks999_liveClass(root, "KSLivePreviewRootView") || !ks999_liveClass(preview, "KSLivePreviewViewController") ||
        preview.viewIfLoaded != root || preview.layout != layout) { nativeLayout(); return; }
    UIViewController *embed = preview.parentViewController;
    // 先完成失去准入、换绑或关态的归还，透传原生也不能遗留旧 pin。
    ks999_updateLivePreviewControls(preview);
    CGFloat height = 0, guideTop = 0;
    if (ks999_livePreviewViewportExtensionForHost(embed.viewIfLoaded) <= 2 ||
        !ks999_liveBottomAnchor(preview, &height, &guideTop)) { nativeLayout(); return; }
    id feed = [embed liveFeed];
    ks999_commitLiveControls(^{
        // 原生仍完整处理商品卡和其点击区；只取消已核实控制区的位移过渡。
        nativeLayout();
        if (preview.layout == layout && preview.parentViewController == embed && [embed liveFeed] == feed)
            ks999_updateLivePreviewControls(preview);
    });
}
