#import "KS999BottomBar.h"
#import "KS999Config.h"
#import "KS999Viewports.h"
#import "KS999BarContrast.h"
#import "KS999BottomTabs.h"
#import "KS999FollowDetail.h"
#import "KS999FeaturedCommentBackdrop.h"
#import "KS999Quicksilver.h"
#import "KS999SpeedTipBackground.h"
#import "KS999VideoBackdrop.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static char ks999_cubeBottomBarStateKey;
static NSHashTable<KS999KwaiCubeBottomBar *> *ks999_mountedBars;

@interface KS999CubeBottomBarState : NSObject
@property (nonatomic, copy) NSArray<CALayer *> *hiddenBackgroundLayers;
@property (nonatomic, strong) UIColor *nativeBackgroundColor;
@property (nonatomic) BOOL updating;
@end
@implementation KS999CubeBottomBarState
@end

static BOOL ks999_ownsBottomBar(KS999KwaiCubeBottomBar *bar) {
    if (!bar.window) return NO;
    KS999KwaiCubeRoot *root = bar.rootVC;
    if (!root) return ks999_quicksilverOwnsBottomBar(bar);
    if (![root isKindOfClass:objc_lookUpClass("KSCubeRootViewController")] || root.boxBarView != bar) return NO;
    UIView *rootView = root.viewIfLoaded;
    return rootView && rootView.window == bar.window && [bar isDescendantOfView:rootView];
}

static void ks999_trackBottomBar(KS999KwaiCubeBottomBar *bar, BOOL owned) {
    if (owned) {
        if (!ks999_mountedBars) ks999_mountedBars = [NSHashTable weakObjectsHashTable];
        [ks999_mountedBars addObject:bar];
    } else {
        [ks999_mountedBars removeObject:bar];
    }
}

static void ks999_restoreBackground(KS999KwaiCubeBottomBar *bar, KS999CubeBottomBarState *state) {
    if (!state.hiddenBackgroundLayers.count && !state.nativeBackgroundColor) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (CALayer *layer in state.hiddenBackgroundLayers) {
        if (layer.superlayer == bar.layer && layer.hidden) layer.hidden = NO;
    }
    if (state.nativeBackgroundColor && !bar.backgroundColor) bar.backgroundColor = state.nativeBackgroundColor;
    [CATransaction commit];
    state.hiddenBackgroundLayers = nil;
    state.nativeBackgroundColor = nil;
}

static void ks999_hideBackground(KS999KwaiCubeBottomBar *bar, KS999CubeBottomBarState *state) {
    UIView *backgrounds[] = {bar.backgroundView, bar.bgImageContentView, bar.blurMaskView, bar.shadowView};
    NSMutableArray<CALayer *> *changed = [NSMutableArray arrayWithCapacity:4];
    NSArray<CALayer *> *previous = state.hiddenBackgroundLayers;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (NSUInteger i = 0; i < sizeof(backgrounds) / sizeof(backgrounds[0]); i++) {
        UIView *view = backgrounds[i];
        if (view.superview != bar) continue;
        CALayer *layer = view.layer;
        if (layer.hidden && ![previous containsObject:layer]) continue;
        if (![changed containsObject:layer]) [changed addObject:layer];
        if (!layer.hidden) layer.hidden = YES;
    }
    for (CALayer *layer in previous) {
        if (![changed containsObject:layer] && layer.superlayer == bar.layer && layer.hidden) layer.hidden = NO;
    }
    UIColor *color = bar.backgroundColor;
    if (color) {
        state.nativeBackgroundColor = color;
        bar.backgroundColor = nil;
    }
    [CATransaction commit];
    state.hiddenBackgroundLayers = changed;
}

void ks999_updateCubeBottomBar(KS999KwaiCubeBottomBar *bar, dispatch_block_t nativeUpdate) {
    if (!NSThread.isMainThread) {
        if (nativeUpdate) nativeUpdate();
        return;
    }
    KS999CubeBottomBarState *state = objc_getAssociatedObject(bar, &ks999_cubeBottomBarStateKey);
    if (state.updating) {
        if (nativeUpdate) nativeUpdate();
        return;
    }
    // 即使透明关闭，按钮重排也需要共享同一个防重入边界。
    if (!state) {
        state = [KS999CubeBottomBarState new];
        objc_setAssociatedObject(bar, &ks999_cubeBottomBarStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    state.updating = YES;
    @try {
        if (nativeUpdate) {
            // 原生重绘前归还背景；普通布局不来回重设标题，避免反复触发布局。
            ks999_restoreBackground(bar, state);
            nativeUpdate();
        }
        BOOL owned = ks999_ownsBottomBar(bar);
        ks999_trackBottomBar(bar, owned);
        // 先让原生完成布局，再排按钮和点击区，最后随动只采仍可见的标题。
        ks999_updateBottomTabs(bar, owned && bar.rootVC != nil);
        if (state && owned && ks999_isBottomBarTransparentEnabled()) ks999_hideBackground(bar, state);
        else ks999_restoreBackground(bar, state);
        ks999_updateBottomBarContrast(bar, state && owned && ks999_isBottomBarTransparentEnabled());
    } @finally {
        state.updating = NO;
    }
    // 独立启动栏没有CubeRoot，不向正式首页发伪视口请求。
    if (bar.rootVC) ks999_requestViewportUpdate(bar);
}

void ks999_refreshRootBottomBar(UIViewController *controller) {
    if (!NSThread.isMainThread || ![controller isKindOfClass:objc_lookUpClass("KSCubeRootViewController")] ||
        ![controller respondsToSelector:@selector(boxBarView)]) return;
    KS999KwaiCubeRoot *root = (KS999KwaiCubeRoot *)controller;
    UIView *bar = root.boxBarView;
    if ([bar isKindOfClass:objc_lookUpClass("KSCubeRFBottomBarView")])
        ks999_updateCubeBottomBar((KS999KwaiCubeBottomBar *)bar, nil);
}

void ks999_refreshCubeBottomBars(void) {
    if (!NSThread.isMainThread) return;
    ks999_refreshSpeedTipBackgrounds();
    ks999_refreshVideoBackdrops();
    ks999_refreshFollowDetails();
    ks999_refreshFeaturedCommentBackdrops();
    for (KS999KwaiCubeBottomBar *bar in ks999_mountedBars.allObjects) {
        ks999_updateCubeBottomBar(bar, nil);
    }
}
