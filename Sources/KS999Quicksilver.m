#import "KS999Quicksilver.h"
#import "KS999QuicksilverNative.h"
#import "KS999QuicksilverPolicy.h"
#import "KS999BottomBar.h"
#import "KS999Config.h"
#import <objc/runtime.h>

@interface KS999QuicksilverScope : NSObject {
@public
    bool consumed;
}
@property (nonatomic, strong) KS999KwaiQuicksilver *owner;
@property (nonatomic, strong) KS999KwaiVideoFeed *feed;
@property (nonatomic, strong) KS999KwaiSlideLayout *config;
@property (nonatomic, strong) UIView *view, *player;
@property (nonatomic, strong) KS999KwaiCubeBottomBar *bar;
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic) CGSize fullSize, nativeSize, slideSize;
@property (nonatomic) double bottom;
@property (nonatomic) BOOL admitted;
@end
@implementation KS999QuicksilverScope
@end

/* 独立命名空间，只在同步原生create调用栈内存在。 */
static KS999QuicksilverScope *ks999_quicksilverScope;

static BOOL ks999_quicksilverClass(id value, const char *name) {
    Class cls=objc_lookUpClass(name);
    return value && cls && [value isKindOfClass:cls];
}
static BOOL ks999_quicksilverExactOwner(id owner) {
    return owner && object_getClass(owner)==objc_lookUpClass("KSQuicksilverViewController");
}
static BOOL ks999_quicksilverSize(CGSize a, CGSize b) {
    return ks999_quicksilverNear(a.width,b.width) && ks999_quicksilverNear(a.height,b.height);
}

BOOL ks999_quicksilverOwnsBottomBar(KS999KwaiCubeBottomBar *bar) {
    if (!NSThread.isMainThread || !ks999_quicksilverClass(bar,"KSCubeRFBottomBarView") || bar.rootVC) return NO;
    UIWindow *window=bar.window;
    KS999KwaiQuicksilver *owner=(id)window.rootViewController;
    if (!window || !ks999_quicksilverExactOwner(owner)) return NO;
    UIView *view=owner.viewIfLoaded;
    if (!view || owner.barView!=bar || bar.superview!=view || view.window!=window) return NO;
    /* returned在移交前先置位：背景仍归当前启动窗，离窗才由原写者还原。 */
    return YES;
}

static KS999QuicksilverFacts ks999_quicksilverFacts(KS999QuicksilverScope *scope) {
    KS999KwaiQuicksilver *owner=scope.owner;
    UIView *view=scope.view, *player=scope.player;
    KS999KwaiCubeBottomBar *bar=scope.bar;
    KS999KwaiSlideLayout *config=scope.config;
    UIWindow *window=scope.window;
    KS999KwaiVideoFeed *feed=scope.feed;
    const BOOL exact=ks999_quicksilverExactOwner(owner);
    const BOOL configValid=ks999_quicksilverClass(config,"KSSlideBrowseLayoutConfig");
    const BOOL video=ks999_quicksilverClass(feed,"KSFeed");
    CGRect rootRect=view && window ? [view convertRect:view.bounds toView:window] : CGRectZero;
    CGRect barRect=bar && view ? [bar convertRect:bar.bounds toView:view] : CGRectZero;
    KS999QuicksilverFacts f={0};
    f.enabled=ks999_isBottomBarTransparentEnabled();
    f.mainThread=NSThread.isMainThread;
    f.exactOwner=exact;
    f.ownsWindow=window && window.rootViewController==owner && view.window==window &&
        !view.hidden && view.alpha>.01 && CGAffineTransformIsIdentity(view.transform) &&
        ks999_quicksilverSize(view.bounds.size,window.bounds.size) &&
        ks999_quicksilverNear(CGRectGetMinX(rootRect),CGRectGetMinX(window.bounds)) &&
        ks999_quicksilverNear(CGRectGetMinY(rootRect),CGRectGetMinY(window.bounds)) &&
        ks999_quicksilverSize(view.bounds.size,scope.fullSize);
    f.ownsPlayer=ks999_quicksilverClass(player,"KSVideoImageView") && player.superview==view &&
        player.window==window && CGAffineTransformIsIdentity(player.transform);
    f.ownsBar=ks999_quicksilverOwnsBottomBar(bar) && bar.window==window &&
        CGAffineTransformIsIdentity(bar.transform) && !bar.hidden && bar.alpha>.01 &&
        ks999_quicksilverNear(CGRectGetMinX(barRect),CGRectGetMinX(view.bounds));
    f.sameBinding=exact && owner.feed==scope.feed && owner.browseLayoutConfig==scope.config &&
        owner.viewIfLoaded==view && owner.playerView==player && owner.barView==bar && configValid &&
        ks999_quicksilverSize(config.browseVCSize,scope.nativeSize) &&
        ks999_quicksilverSize(config.slideVCSize,scope.slideSize) &&
        ks999_quicksilverNear(config.bottomTabBarHeight,scope.bottom);
    f.ordinaryVideo=video && feed.isVideo && !feed.isPanoramicVideo && ![feed kIsAd];
    // Duo 的 Pad 视频策略可在普通 iPhone 视频上为真。这里按实际布局模式准入。
    f.nonDuo=exact && ![owner shouldUseDuoLayoutRules] && ![owner useDuoSingleImageLayout] &&
        ![owner shouldUseDuoPlayerLayout];
    f.phone=UIDevice.currentDevice.userInterfaceIdiom==UIUserInterfaceIdiomPhone;
    f.returned=!exact || owner.hasReturnToFeaturedNormally;
    f.fallback=!exact || owner.hasFallbackToFeatured;
    f.configTransparent=configValid && config.isTransparentBottomBar;
    f.width=scope.fullSize.width; f.height=scope.fullSize.height;
    f.nativeWidth=scope.nativeSize.width; f.nativeHeight=scope.nativeSize.height;
    f.configSlideWidth=scope.slideSize.width; f.configSlideHeight=scope.slideSize.height;
    f.bottom=scope.bottom; f.barWidth=barRect.size.width;
    f.barTop=CGRectGetMinY(barRect)-CGRectGetMinY(view.bounds); f.barHeight=barRect.size.height;
    return f;
}

id ks999_runQuicksilverPhotoLayout(id value, id feed, id (^nativeLayout)(void)) {
    if (!NSThread.isMainThread) return nativeLayout();
    KS999QuicksilverScope *previous=ks999_quicksilverScope;
    KS999QuicksilverScope *scope=[KS999QuicksilverScope new];
    /* 失败的启动调用也占独立槽，不能误消费外层详情scope。 */
    ks999_quicksilverScope=scope;
    @try {
        if (ks999_quicksilverExactOwner(value)) {
            KS999KwaiQuicksilver *owner=value;
            scope.owner=owner; scope.feed=feed; scope.config=owner.browseLayoutConfig;
            scope.view=owner.viewIfLoaded; scope.window=scope.view.window;
            scope.player=owner.playerView; scope.bar=(id)owner.barView;
            scope.fullSize=scope.view.bounds.size;
            if (ks999_quicksilverClass(scope.config,"KSSlideBrowseLayoutConfig")) {
                scope.nativeSize=scope.config.browseVCSize; scope.slideSize=scope.config.slideVCSize;
                scope.bottom=scope.config.bottomTabBarHeight;
                scope.admitted=ks999_quicksilverContextEligible(ks999_quicksilverFacts(scope));
            }
        }
        return nativeLayout();
    } @finally { ks999_quicksilverScope=previous; }
}

BOOL ks999_quicksilverPhotoScopeActive(void) {
    return NSThread.isMainThread && ks999_quicksilverScope!=nil;
}
BOOL ks999_planQuicksilverPhotoInput(id config, id model, id nativeInput, CGSize *target) {
    KS999QuicksilverScope *scope=NSThread.isMainThread?ks999_quicksilverScope:nil;
    if (!scope || !scope.admitted || !target) return NO;
    KS999QuicksilverFacts facts=ks999_quicksilverFacts(scope);
    facts.sameConfig=config==scope.config;
    id modelFeed=ks999_quicksilverClass(model,"KSFeedViewModel") && [model respondsToSelector:@selector(feed)] ? [model feed] : nil;
    facts.sameModelFeed=modelFeed==scope.feed && modelFeed!=nil;
    facts.temporaryInput=nativeInput!=config && ks999_quicksilverClass(nativeInput,"KSSlideFeedPhotoLayoutConfig");
    if (!facts.temporaryInput) return NO;
    KS999KwaiFollowMediaInput *input=nativeInput;
    facts.fullScreenPhone=input.isFullScreenPhone;
    facts.inputTransparent=input.isTransparentBottomBar;
    facts.sourceWidth=input.slideVCSize.width; facts.sourceHeight=input.slideVCSize.height;
    facts.sourceBottom=input.feedBottomBarHeight;
    if (!ks999_quicksilverCanNormalize(facts) || !ks999_quicksilverTakeInput(&scope->consumed,facts)) return NO;
    *target=scope.fullSize;
    return YES;
}

void ks999_finishQuicksilverBottomBar(id value) {
    if (!NSThread.isMainThread || !ks999_quicksilverExactOwner(value)) return;
    KS999KwaiCubeBottomBar *bar=(id)[value barView];
    if (ks999_quicksilverOwnsBottomBar(bar)) ks999_updateCubeBottomBar(bar,nil);
}
