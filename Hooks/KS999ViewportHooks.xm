#import <objc/runtime.h>
#import <string.h>
#import "KS999Viewports.h"
#import "KS999BottomBar.h"
#import "KS999FollowDetail.h"
#import "KS999FeaturedCommentBackdrop.h"
#import "KS999HomeChannelRuntime.h"
#import "KS999SpeedTipBackground.h"
#import "KS999VideoBackdrop.h"

%group KS999VideoBackdrop
%hook KS999KwaiVideoBackdrop
- (void)setHidden:(BOOL)hidden {
    BOOL applied = NO;
    @try { applied = ks999_videoBackdropPrepare(self, hidden); }
    @catch (__unused NSException *exception) { applied = NO; }
    @try { %orig(hidden); }
    @finally {
        if (applied) {
            @try { ks999_videoBackdropDidApply(self); }
            @catch (__unused NSException *exception) {}
        }
    }
}
%end
%end

%group KS999SpeedTipBackground
%hook KS999KwaiSpeedTip
- (void)setBackgroundColor:(UIColor *)color {
    UIColor *replacement = color;
    BOOL redirect = NO;
    @try { redirect = ks999_speedTipPrepareNativeBackground(self, color, &replacement); }
    @catch (__unused NSException *exception) { redirect = NO; }
    @try { %orig(redirect ? replacement : color); }
    @finally {
        if (redirect) {
            @try { ks999_speedTipDidRedirectNativeBackground(self); }
            @catch (__unused NSException *exception) {}
        }
    }
}
- (void)showTipViewIn:(UIView *)host onlyTextTip:(id)onlyTextTip playBackRate:(double)playBackRate
           isCartoon:(BOOL)isCartoon isGallery:(BOOL)isGallery isAd:(BOOL)isAd tipType:(unsigned long long)tipType {
    BOOL began = NO, nativeCompleted = NO;
    @try { began = ks999_speedTipBeginShow(self, host); }
    @catch (__unused NSException *exception) { began = NO; }
    @try {
        %orig(host, onlyTextTip, playBackRate, isCartoon, isGallery, isAd, tipType);
        nativeCompleted = YES;
    } @finally {
        if (began) {
            @try { ks999_speedTipFinishShow(self, host, began, nativeCompleted); }
            @catch (__unused NSException *exception) {}
        }
    }
}
- (void)didMoveToWindow {
    %orig;
    @try { ks999_speedTipDidMoveToWindow(self); } @catch (__unused NSException *exception) {}
}
%end
%end

static void ks999_requestViewportForScroll(UIScrollView *scroll) {
    for (UIResponder *r = scroll.nextResponder; r; r = r.nextResponder) {
        if (![r isKindOfClass:UIViewController.class]) continue;
        ks999_updateFollowBrowse((UIViewController *)r);
        ks999_requestViewportForController((UIViewController *)r);
        return;
    }
}

%group KS999ViewportCubeSwitch
%hook KS999KwaiCubeBox
- (void)p_finishedSwitchVCTransitionWithSelectedIndex:(unsigned long long)index {
    %orig;
    ks999_requestViewportForController(self);
    ks999_refreshHomeChannelsForController(self);
}
%end
%end

%group KS999ViewportRootAppearance
%hook KS999KwaiCubeRootAppearance
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    ks999_refreshRootBottomBar(self);
    ks999_refreshFeaturedCommentBackdrops();
    ks999_refreshHomeChannelsForController(self);
}
- (void)viewDidLayoutSubviews {
    %orig;
    ks999_finishFeaturedViewportLayout(self);
    ks999_refreshRootBottomBar(self);
    ks999_refreshFeaturedCommentBackdrops();
    ks999_homeChannelRootLayout(self);
}
%end
%end

%group KS999ViewportFriendsSwitch
%hook KS999KwaiFriendsContainer
- (void)pageIndexChangedFrom:(unsigned long long)oldIndex to:(unsigned long long)newIndex {
    %orig;
    ks999_requestViewportForController(self);
}
%end
%end

%group KS999ViewportMall
%hook KS999KwaiMallPage
- (double)getBottomOffset {
    const double offset = %orig;
    return ks999_mallBottomOffset(self, offset);
}
%end
%hook KS999KwaiMallRoot
- (void)p_layoutRootForHost:(UIView *)host {
    ks999_runMallRootLayout(self, host, ^{ %orig(host); });
}
%end
%hook KS999KwaiMallContainer
- (void)viewDidLayoutSubviews {
    %orig;
    ks999_requestViewportForController(self);
}
%end
%end

%group KS999ViewportNearby
%hook KS999KwaiNearby
- (void)viewDidLayoutSubviews {
    %orig;
    ks999_requestViewportForController(self);
}
%end
%end

%group KS999ViewportLocalLife
%hook KS999KwaiLocalLife
- (void)uiManagerDidPerformMounting:(id)manager {
    %orig;
    __weak UIViewController *owner = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        ks999_requestViewportForController(owner);
    });
}
- (void)viewDidLayoutSubviews {
    %orig;
    ks999_requestViewportForController(self);
}
%end
%end

%group KS999ViewportFeed
%hook KS999KwaiVideoBrowse
- (void)viewDidLayoutSubviews {
    %orig;
    if ([self isKindOfClass:objc_lookUpClass("KSGRTabBarFeaturedBrowseViewController")]) {
        ks999_finishFeaturedViewportLayout(self);
    } else if ([self isKindOfClass:objc_lookUpClass("KSGRFriendsSlideViewController")]) {
        ks999_requestViewportForController(self);
    } else {
        ks999_updateFollowBrowse(self);
    }
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    ks999_restoreFollowBrowse(self);
    ks999_retireFeaturedCommentBackdrop(self);
}
%end
%hook KS999KwaiVideoTable
- (void)scrollViewDidEndDragging:(UIScrollView *)scroll willDecelerate:(BOOL)decelerate {
    %orig;
    if (!decelerate && scroll == self) ks999_requestViewportForScroll(scroll);
}
- (void)scrollViewDidEndDecelerating:(UIScrollView *)scroll {
    %orig;
    if (scroll == self) ks999_requestViewportForScroll(scroll);
}
- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scroll {
    %orig;
    if (scroll == self) ks999_requestViewportForScroll(scroll);
}
%end
%end

%group KS999ViewportFeaturedMedia
%hook KS999KwaiFeaturedDetail
- (void)viewDidLayoutSubviews {
    %orig;
    ks999_requestFeaturedMediaUpdate(self);
    ks999_refreshFeaturedCommentBackdrops();
}
%end
%end

%group KS999ViewportPlayerControls
%hook KS999KwaiControlManager
- (void)iterateToUpdateViewFrames {
    ks999_runPlayerControlsLayout(self, ^{ %orig; });
}

// 单项更新会直接调用分组布局，沿用完整排版的底边预留。
- (void)updateLayoutWithItems:(id)items majorDirection:(unsigned long long)direction mapTable:(id)mapTable {
    ks999_runPlayerControlsLayout(self, ^{ %orig(items, direction, mapTable); });
}
%end
%hook KS999KwaiControlContext
- (UIEdgeInsets)superInsets {
    return ks999_playerControlInsets(self, %orig);
}
%end
%end

%group KS999ViewportAdPlayerControls
%hook KS999KwaiAdDetail
- (void)viewDidLayoutSubviews {
    %orig;
    ks999_updateAdPlayerControls(self);
}
- (void)_layoutComponents {
    %orig;
    ks999_updateAdPlayerControls(self);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    ks999_restoreAdPlayerControls(self);
}
%end
%end

%group KS999ViewportFeaturedComment
%hook KS999KwaiFeaturedCommentDetail
- (void)setIsVideoZoomingModeUsed:(BOOL)zooming {
    ks999_runFeaturedCommentTransition(self, zooming, ^{ %orig(zooming); });
}
%end
%end

static BOOL ks999_featuredCommentSetter(Method method) {
    if (!method || method_getNumberOfArguments(method) != 3 ||
        strcmp(method_getTypeEncoding(method), "v20@0:8B16")) return NO;
    char type[64] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (strcmp(type, @encode(void))) return NO;
    method_getArgumentType(method, 0, type, sizeof(type));
    if (strcmp(type, @encode(id))) return NO;
    method_getArgumentType(method, 1, type, sizeof(type));
    if (strcmp(type, @encode(SEL))) return NO;
    method_getArgumentType(method, 2, type, sizeof(type));
    return strcmp(type, @encode(BOOL)) == 0;
}

static BOOL ks999_speedTipMethodABI(Class cls, SEL selector, const char *encoding) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    return method && !strcmp(method_getTypeEncoding(method), encoding);
}

BOOL ks999_installVideoBackdropHooks(void) {
    static BOOL installed;
    if (installed) return YES;
    Class cls = objc_lookUpClass("KSCommentFakeInputViewContainer");
    Method method = cls ? class_getInstanceMethod(cls, @selector(setHidden:)) : NULL;
    if (!method || strcmp(method_getTypeEncoding(method), "v20@0:8B16")) return NO;
    %init(KS999VideoBackdrop, KS999KwaiVideoBackdrop = cls);
    installed = YES;
    return YES;
}

BOOL ks999_installSpeedTipBackgroundHooks(void) {
    static BOOL installed;
    if (installed) return YES;
    Class tip = objc_lookUpClass("KSTabbarPhotoPressControlSpeedTipView");
    if (!tip || !ks999_speedTipMethodABI(tip, @selector(setBackgroundColor:), "v24@0:8@16") ||
        !ks999_speedTipMethodABI(tip,
            @selector(showTipViewIn:onlyTextTip:playBackRate:isCartoon:isGallery:isAd:tipType:),
            "v60@0:8@16@24d32B40B44B48Q52") ||
        !ks999_speedTipMethodABI(tip, @selector(didMoveToWindow), "v16@0:8")) return NO;
    %init(KS999SpeedTipBackground, KS999KwaiSpeedTip = tip);
    installed = YES;
    return YES;
}

BOOL ks999_installViewportHooks(void) {
    static BOOL featuredComment;
    if (!featuredComment) {
        Class detail = objc_lookUpClass("KSTabBarNewSlideFeedViewController");
        Method setter = detail ? class_getInstanceMethod(detail, @selector(setIsVideoZoomingModeUsed:)) : NULL;
        if (ks999_featuredCommentSetter(setter)) {
            %init(KS999ViewportFeaturedComment, KS999KwaiFeaturedCommentDetail = detail);
            featuredComment = YES;
        }
    }
    // This optional capability is deliberately absent from the core return gate.
    static BOOL cube, root, friends, mall, nearby, life, feed, controls, adControls, featuredMedia;
    if (!cube) {
        Class cls = objc_lookUpClass("KSCubeBoxViewController");
        if (cls && class_getInstanceMethod(cls, @selector(p_finishedSwitchVCTransitionWithSelectedIndex:))) {
            %init(KS999ViewportCubeSwitch, KS999KwaiCubeBox = cls);
            cube = YES;
        }
    }
    if (!root) {
        Class cls = objc_lookUpClass("KSCubeRootViewController");
        if (cls && class_getInstanceMethod(cls, @selector(viewDidAppear:)) &&
            class_getInstanceMethod(cls, @selector(viewDidLayoutSubviews))) {
            %init(KS999ViewportRootAppearance, KS999KwaiCubeRootAppearance = cls);
            root = YES;
        }
    }
    if (!friends) {
        Class cls = objc_lookUpClass("KSSocialNotifyFriendPageViewController");
        if (cls && class_getInstanceMethod(cls, @selector(pageIndexChangedFrom:to:))) {
            %init(KS999ViewportFriendsSwitch, KS999KwaiFriendsContainer = cls);
            friends = YES;
        }
    }
    if (!mall) {
        Class page = objc_lookUpClass("KSMNexPage");
        Class root = objc_lookUpClass("KSMNexHomePageContainer");
        Class controller = objc_lookUpClass("KSMerchantMallContainerViewController");
        if (page && root && controller && class_getInstanceMethod(page, @selector(getBottomOffset)) &&
            class_getInstanceMethod(root, @selector(p_layoutRootForHost:)) &&
            class_getInstanceMethod(controller, @selector(viewDidLayoutSubviews))) {
            %init(KS999ViewportMall, KS999KwaiMallPage = page, KS999KwaiMallRoot = root,
                                    KS999KwaiMallContainer = controller);
            mall = YES;
        }
    }
    if (!nearby) {
        Class cls = objc_lookUpClass("KSGeminiMortiseLocalViewController");
        if (cls && class_getInstanceMethod(cls, @selector(viewDidLayoutSubviews))) {
            %init(KS999ViewportNearby, KS999KwaiNearby = cls);
            nearby = YES;
        }
    }
    if (!life) {
        Class cls = objc_lookUpClass("KSLLHomePageViewController");
        if (cls && class_getInstanceMethod(cls, @selector(viewDidLayoutSubviews)) &&
            class_getInstanceMethod(cls, @selector(uiManagerDidPerformMounting:))) {
            %init(KS999ViewportLocalLife, KS999KwaiLocalLife = cls);
            life = YES;
        }
    }
    if (!feed) {
        Class browse = objc_lookUpClass("KSGRTabBarBrowseViewController");
        Class table = objc_lookUpClass("KSGRBrowseTableView");
        if (browse && table && class_getInstanceMethod(browse, @selector(viewDidLayoutSubviews)) &&
            class_getInstanceMethod(browse, @selector(viewDidDisappear:)) &&
            class_getInstanceMethod(table, @selector(scrollViewDidEndDragging:willDecelerate:)) &&
            class_getInstanceMethod(table, @selector(scrollViewDidEndDecelerating:)) &&
            class_getInstanceMethod(table, @selector(scrollViewDidEndScrollingAnimation:))) {
            %init(KS999ViewportFeed, KS999KwaiVideoBrowse = browse, KS999KwaiVideoTable = table);
            feed = YES;
        }
    }
    if (feed && !controls) {
        Class manager = objc_lookUpClass("KSTangramLayoutManager");
        Class context = objc_lookUpClass("KSTangramSlideLayoutContext");
        Method entry = class_getInstanceMethod(manager, @selector(updateLayoutWithItems:majorDirection:mapTable:));
        if (manager && context && entry && !strcmp(method_getTypeEncoding(entry), "v40@0:8@16Q24@32") &&
            class_getInstanceMethod(manager, @selector(iterateToUpdateViewFrames)) &&
            class_getInstanceMethod(manager, @selector(context)) && class_getInstanceMethod(context, @selector(superInsets))) {
            %init(KS999ViewportPlayerControls, KS999KwaiControlManager = manager,
                                              KS999KwaiControlContext = context);
            controls = YES;
        }
    }
    if (feed && !adControls) {
        Class cls = objc_lookUpClass("KSAdTabBarFeedViewController");
        if (cls && class_getInstanceMethod(cls, @selector(viewDidLayoutSubviews)) &&
            class_getInstanceMethod(cls, @selector(_layoutComponents)) &&
            class_getInstanceMethod(cls, @selector(viewDidDisappear:))) {
            %init(KS999ViewportAdPlayerControls, KS999KwaiAdDetail = cls);
            adControls = YES;
        }
    }
    if (!featuredMedia) {
        Class detail = objc_lookUpClass("KSTabBarNewSlideFeedViewController");
        Class photo = objc_lookUpClass("KSTabBarFeedPhotoComponent");
        if (detail && photo && class_getInstanceMethod(detail, @selector(viewDidLayoutSubviews)) &&
            class_getInstanceMethod(detail, @selector(photoComponent)) &&
            class_getInstanceMethod(photo, @selector(resetComponentFrame))) {
            %init(KS999ViewportFeaturedMedia, KS999KwaiFeaturedDetail = detail);
            featuredMedia = YES;
        }
    }
    (void)ks999_installSpeedTipBackgroundHooks(); // Independent optional capability; not part of the legacy gate.
    (void)ks999_installVideoBackdropHooks(); // Same independent optional gate.
    return cube && root && friends && mall && nearby && life && feed && controls && adControls && featuredMedia;
}
