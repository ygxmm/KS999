#import "KS999Viewports.h"
#import "KS999ViewportNative.h"
#import "KS999ViewportPolicy.h"
#import "KS999Config.h"
#import "KS999LivePreview.h"
#import "KS999FollowDetail.h"
#import "KS999FeaturedCommentBackdrop.h"
#import "KS999LivePreviewPolicy.h"
#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>
#import <string.h>

static char ks999_viewportKey;
static char ks999_mallViewportKey;
static char ks999_feedViewportKey;
static char ks999_adControlAnchorKey;
static char ks999_failedFeaturedMediaLayoutKey;

// 仅在主线程同步调用原生布局时有效。
static id ks999_mallLayoutPage;
static CGFloat ks999_mallLayoutBarHeight;
static id ks999_playerLayoutManager;
static id ks999_playerLayoutContext;
static CGFloat ks999_playerNativeHeight;
static CGFloat ks999_playerFullHeight;

@interface KS999ViewportFrame : NSObject
@property (nonatomic, weak) UIView *view;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic) CGRect nativeFrame;
@property (nonatomic) CGRect appliedFrame;
@end
@implementation KS999ViewportFrame
@end

@interface KS999ViewportScroll : NSObject
@property (nonatomic, weak) UIScrollView *view;
@property (nonatomic) CGFloat nativeBottom;
@property (nonatomic) CGFloat appliedBottom;
@property (nonatomic) BOOL applied;
@end
@implementation KS999ViewportScroll
@end

@interface KS999FeedViewport : NSObject
@property (nonatomic, weak) KS999KwaiSlideBrowse *owner;
@property (nonatomic, weak) KS999KwaiCubeBottomBar *bar;
@property (nonatomic, weak) KS999KwaiSlideLayout *config;
@property (nonatomic, weak) UIScrollView *table;
@property (nonatomic) CGSize nativeSize;
@property (nonatomic) CGSize appliedSize;
@property (nonatomic) BOOL restoredConfig;
@property (nonatomic, strong) NSHashTable<UIViewController *> *adDetails;
// Weak identity snapshot used only to borrow an already-applied full lease while
// the native bar is hidden for long-press speed playback.
@property (nonatomic, strong) KS999FeaturedCommentBinding *speedAnchor;
@property (nonatomic, weak) id speedItem;
@property (nonatomic) unsigned long long speedIndex;
@end
@implementation KS999FeedViewport
@end

@interface KS999AdControlAnchor : NSObject
@property (nonatomic, weak) KS999FeedViewport *viewport;
@property (nonatomic, weak) NSLayoutConstraint *constraint;
@property (nonatomic) CGFloat nativeConstant;
@property (nonatomic) CGFloat appliedConstant;
@end
@implementation KS999AdControlAnchor
@end

// A close can borrow the already verified full height only until the native
// bar returns. Weak identity keeps the permission tied to this physical card.
@interface KS999FeaturedCommentViewportClose : NSObject
@property (nonatomic, strong) KS999FeedViewport *record;
@property (nonatomic, strong) KS999FeaturedCommentBinding *binding;
@property (nonatomic) CGRect strip;
@property (nonatomic, copy) BOOL (^current)(void);
@property (nonatomic) BOOL attempted;
@end
@implementation KS999FeaturedCommentViewportClose
@end

@interface KS999ViewportState : NSObject
@property (nonatomic, weak) KS999KwaiCubeBottomBar *bar;
@property (nonatomic, weak) UIViewController *listOwner;
@property (nonatomic, weak) UIView *listRoot;
@property (nonatomic, weak) UIView *listWrapper;
@property (nonatomic, weak) UIScrollView *listViewport;
@property (nonatomic, weak) id mallContainer;
@property (nonatomic, weak) id mallPage;
@property (nonatomic, weak) UIView *mallHost;
@property (nonatomic) CGRect mallStrip;
@property (nonatomic) BOOL mallApplied;
@property (nonatomic, copy) NSArray<KS999ViewportFrame *> *frames;
@property (nonatomic, strong) KS999ViewportScroll *scroll;
@property (nonatomic, strong) NSMapTable<KS999KwaiSlideBrowse *, KS999FeedViewport *> *feeds;
@property (nonatomic, strong) KS999FeaturedCommentViewportClose *commentClose;
@property (nonatomic) BOOL queued;
@property (nonatomic) BOOL updating;
@end
@implementation KS999ViewportState
@end

static BOOL ks999_legacyFeedReady(KS999KwaiSlideBrowse *owner, UIScrollView *table, KS999KwaiSlideLayout *config);
static BOOL ks999_videoZooming(UIViewController *detail);
static KS999ViewportSize ks999_policySize(CGSize size);
static KS999FeaturedCommentBinding *ks999_resolveFeaturedFeedBinding(
    KS999FeedViewport *record, id *itemOut, unsigned long long *indexOut);
static BOOL ks999_featuredSpeedViewportCanHoldForHost(
    KS999ViewportState *state, KS999FeedViewport *record, UIView *host);

static BOOL ks999_isClass(id obj, const char *name) {
    Class cls = objc_lookUpClass(name);
    return cls && [obj isKindOfClass:cls];
}

static BOOL ks999_containsController(UIViewController *parent, UIViewController *child) {
    for (NSUInteger depth = 0; child && depth < 16; depth++, child = child.parentViewController) {
        if (child == parent) return YES;
    }
    return NO;
}

static BOOL ks999_near(CGFloat a, CGFloat b) {
    return isfinite(a) && isfinite(b) && fabs(a - b) <= 2.0;
}

static BOOL ks999_sameWidth(CGRect frame, CGRect area) {
    return ks999_near(CGRectGetMinX(frame), CGRectGetMinX(area)) &&
        ks999_near(CGRectGetMaxX(frame), CGRectGetMaxX(area));
}

static CGRect ks999_rectForView(UIView *view, UIWindow *window) {
    return [view convertRect:view.bounds toView:window];
}

static BOOL ks999_visibleView(UIView *view, UIWindow *window) {
    if (!view || view.window != window) return NO;
    for (UIView *v = view; v; v = v.superview) {
        if (v.hidden || v.alpha <= 0.01) return NO;
        if (v == window) return YES;
    }
    return NO;
}

// A hidden bar is eligible only through the same-item comment-close transaction.
static CGRect ks999_bottomStrip(KS999KwaiCubeBottomBar *bar, BOOL allowHidden) {
    KS999KwaiCubeRoot *root = bar.rootVC;
    UIWindow *window = bar.window;
    UIView *view = root.viewIfLoaded;
    if (!window || !ks999_isClass(root, "KSCubeRootViewController") || root.boxBarView != bar ||
        view.window != window || ![bar isDescendantOfView:view] ||
        (bar.hidden && allowHidden ? !ks999_visibleView(bar.superview, window) || bar.alpha <= .01
                                  : !ks999_visibleView(bar, window))) return CGRectNull;
    UINavigationController *navigation = root.navigationController;
    if (navigation.topViewController && !ks999_containsController(navigation.topViewController, root)) return CGRectNull;
    for (UIViewController *vc = root; vc; vc = vc.parentViewController) {
        if (vc.presentedViewController.viewIfLoaded.window == window) return CGRectNull;
    }
    CGRect strip = ks999_rectForView(bar, window);
    CGRect rootFrame = ks999_rectForView(view, window);
    if (!ks999_sameWidth(strip, rootFrame) || CGRectGetHeight(strip) <= 2 ||
        !ks999_near(CGRectGetMaxY(strip), CGRectGetMaxY(rootFrame)) ||
        !ks999_near(CGRectGetMaxY(strip), CGRectGetMaxY(window.bounds))) return CGRectNull;
    return strip;
}

static CGRect ks999_activeStrip(KS999KwaiCubeBottomBar *bar) {
    return ks999_bottomStrip(bar, NO);
}

static BOOL ks999_matchesPage(UIViewController *vc, long long pageID, NSString *subID) {
    id config = [vc respondsToSelector:@selector(cubePageConfig)] ? [vc cubePageConfig] : nil;
    return [config respondsToSelector:@selector(cubePageId)] && [config respondsToSelector:@selector(cubePageSubId)] &&
        [config cubePageId] == pageID && [[config cubePageSubId] isEqualToString:subID];
}

static BOOL ks999_fillsStrip(UIViewController *vc, UIWindow *window, CGRect strip) {
    UIView *view = vc.viewIfLoaded;
    if (!ks999_visibleView(view, window)) return NO;
    CGRect area = ks999_rectForView(view, window);
    return ks999_sameWidth(area, strip) && CGRectGetMinY(area) < CGRectGetMinY(strip) &&
        ks999_near(CGRectGetMaxY(area), CGRectGetMaxY(strip));
}

static UIViewController *ks999_findFriends(UIViewController *vc, UIWindow *window, CGRect strip, NSUInteger depth) {
    if (!vc || depth > 6 || !ks999_visibleView(vc.viewIfLoaded, window)) return nil;
    if (ks999_isClass(vc, "KSGRFriendsSlideViewController")) {
        UIViewController *container = vc.parentViewController;
        if (ks999_isClass(container, "KSSocialNotifyFriendPageViewController") &&
            [container respondsToSelector:@selector(selectedVC)] && [container selectedVC] == vc &&
            ks999_fillsStrip(vc, window, strip)) return vc;
        return nil;
    }
    for (UIViewController *child in vc.childViewControllers) {
        UIViewController *found = ks999_findFriends(child, window, strip, depth + 1);
        if (found) return found;
    }
    return nil;
}

static UIViewController *ks999_selectedViewport(KS999KwaiCubeRoot *root, UIWindow *window, CGRect strip) {
    UIViewController *top = [root respondsToSelector:@selector(selectedVC)] ? [root selectedVC] : nil;
    if (!top || !ks999_containsController(root, top)) return nil;
    if (ks999_matchesPage(top, 6, @"msg") && ks999_isClass(top, "KSSocialSideBarBasePageViewController"))
        return ks999_findFriends(top, window, strip, 0);
    if (ks999_matchesPage(top, 5, @"feature") && ks999_isClass(top, "KSGRTabBarFeaturedBrowseViewController"))
        return ks999_fillsStrip(top, window, strip) ? top : nil;
    if (!ks999_matchesPage(top, 1, @"topHome")) return nil;
    UIViewController *vc = top;
    for (NSUInteger depth = 0; depth < 4 && [vc respondsToSelector:@selector(selectedVC)]; depth++) {
        UIViewController *next = [vc selectedVC];
        if (!next || next == vc || !ks999_containsController(vc, next)) return nil;
        vc = next;
        if (!ks999_fillsStrip(vc, window, strip)) continue;
        if ((ks999_isClass(vc, "KSMerchantMallContainerViewController") && ks999_matchesPage(vc, 12, @"mall")) ||
            (ks999_isClass(vc, "KSGeminiMortiseLocalViewController") && ks999_matchesPage(vc, 4, @"nearby")) ||
            (ks999_isClass(vc, "KSLLHomePageViewController") && ks999_matchesPage(vc, 56, @"localLife"))) return vc;
    }
    return nil;
}

static void ks999_restoreScroll(KS999ViewportState *state) {
    KS999ViewportScroll *record = state.scroll;
    UIScrollView *scroll = record.view;
    state.scroll = nil;
    if (!scroll || !record.applied) return;
    UIEdgeInsets insets = scroll.contentInset;
    if (insets.bottom == record.appliedBottom) {
        insets.bottom = record.nativeBottom;
        scroll.contentInset = insets;
    }
}

static void ks999_applyScrollInset(KS999ViewportState *state, UIScrollView *scroll, CGFloat overlap) {
    if (state.scroll.view != scroll) ks999_restoreScroll(state);
    if (!scroll) return;
    if (!state.scroll) {
        state.scroll = [KS999ViewportScroll new];
        state.scroll.view = scroll;
    }
    KS999ViewportScroll *record = state.scroll;
    UIEdgeInsets insets = scroll.contentInset;
    if (!record.applied || insets.bottom != record.appliedBottom) record.nativeBottom = insets.bottom;
    const CGFloat automatic = scroll.adjustedContentInset.bottom - insets.bottom;
    record.appliedBottom = ks999_scrollBottomInset(record.nativeBottom, automatic, overlap);
    record.applied = YES;
    if (insets.bottom != record.appliedBottom) {
        insets.bottom = record.appliedBottom;
        scroll.contentInset = insets;
    }
}

static BOOL ks999_ownsHeight(UIView *view, KS999ViewportFrame *record) {
    return view && record.view == view && record.parent && view.superview == record.parent &&
        CGAffineTransformIsIdentity(view.transform) && view.frame.size.height == record.appliedFrame.size.height;
}

static void ks999_restoreFrame(KS999ViewportFrame *record) {
    UIView *view = record.view;
    if (!ks999_ownsHeight(view, record)) return;
    CGRect frame = view.frame;
    frame.size.height = record.nativeFrame.size.height;
    view.frame = frame;
}

static void ks999_clearFrames(KS999ViewportState *state) {
    ks999_restoreScroll(state);
    for (KS999ViewportFrame *record in state.frames.reverseObjectEnumerator) ks999_restoreFrame(record);
    state.frames = nil;
    state.listRoot = nil;
    state.listWrapper = nil;
    state.listViewport = nil;
}

static CGRect ks999_unadjustedFrame(UIView *view, NSArray<KS999ViewportFrame *> *previous) {
    CGRect frame = view.frame;
    for (KS999ViewportFrame *record in previous) {
        if (ks999_ownsHeight(view, record)) {
            frame.size.height = record.nativeFrame.size.height;
            break;
        }
    }
    return frame;
}

static NSArray<KS999ViewportFrame *> *ks999_listFrames(UIScrollView *scroll, UIView *root, UIWindow *window,
                                                      CGRect strip, NSArray<KS999ViewportFrame *> *previous,
                                                      BOOL reactList) {
    if (!ks999_visibleView(scroll, window) || ![scroll isDescendantOfView:root]) return nil;
    NSMutableArray<KS999ViewportFrame *> *frames = [NSMutableArray array];
    for (UIView *v = scroll; v != root && v && v.superview; v = v.superview) {
        const CGRect native = ks999_unadjustedFrame(v, previous);
        const CGRect area = [v.superview convertRect:native toView:window];
        const CGFloat delta = ks999_viewportExtension(CGRectGetMaxY(area), CGRectGetMinY(strip), CGRectGetMaxY(strip));
        if (!delta) {
            if (v == scroll || (v.clipsToBounds && CGRectGetMaxY(area) + 2 < CGRectGetMaxY(strip))) return nil;
            continue;
        }
        if (!ks999_sameWidth(area, strip) || !CGAffineTransformIsIdentity(v.transform) ||
            CGRectGetHeight(area) <= CGRectGetHeight(strip) * 2 ||
            (v != scroll && (!reactList || !ks999_isClass(v, "RCTView")))) return nil;
        const CGRect extended = CGRectMake(CGRectGetMinX(area), CGRectGetMinY(area),
                                           CGRectGetWidth(area), CGRectGetHeight(area) + delta);
        CGRect local = [v.superview convertRect:extended fromView:window];
        if (!ks999_near(CGRectGetMinY(local), CGRectGetMinY(native)) ||
            !ks999_near(CGRectGetWidth(local), CGRectGetWidth(native)) || local.size.height <= native.size.height) return nil;
        local.origin = native.origin;
        local.size.width = native.size.width;
        KS999ViewportFrame *record = [KS999ViewportFrame new];
        record.view = v;
        record.parent = v.superview;
        record.nativeFrame = native;
        record.appliedFrame = local;
        [frames addObject:record];
    }
    return frames.count ? frames : nil;
}

static void ks999_applyList(KS999ViewportState *state, UIViewController *owner, UIWindow *window, CGRect strip) {
    UIScrollView *scroll = nil;
    UIView *wrapper = nil;
    UIView *root = owner.viewIfLoaded;
    const BOOL reactList = ks999_isClass(owner, "KSLLHomePageViewController");
    if (reactList && [owner respondsToSelector:@selector(rnVC)] && [owner respondsToSelector:@selector(flatList)] &&
        [owner respondsToSelector:@selector(observerRefreshScrollView)]) {
        UIViewController *rn = [owner rnVC];
        UIView *flatList = [owner flatList];
        if ([rn respondsToSelector:@selector(rootViewOfContainer)] && ks999_isClass(flatList, "RCTScrollView") &&
            [flatList respondsToSelector:@selector(scrollView)]) {
            UIScrollView *inner = [owner observerRefreshScrollView];
            UIView *rnRoot = [rn rootViewOfContainer];
            if (ks999_isClass(inner, "RCTCustomScrollView") && [flatList scrollView] == inner &&
                [inner isDescendantOfView:flatList] && rnRoot != root && [rnRoot isDescendantOfView:root] &&
                ks999_near(CGRectGetMaxY(ks999_rectForView(rnRoot, window)), CGRectGetMaxY(strip))) {
                root = rnRoot;
                wrapper = flatList;
                scroll = inner;
            }
        }
    } else if (ks999_isClass(owner, "KSGeminiMortiseLocalViewController") &&
               [owner respondsToSelector:@selector(mortiseController)] &&
               [owner respondsToSelector:@selector(feedCollectionView)]) {
        id mortise = [owner mortiseController];
        if (ks999_isClass(mortise, "KSGeminiMortiseController") &&
            [mortise respondsToSelector:@selector(viewController)] && [mortise viewController] == owner &&
            [mortise respondsToSelector:@selector(collectionView)] && [mortise respondsToSelector:@selector(mortiseVCConfig)]) {
            id config = [mortise mortiseVCConfig];
            UICollectionView *collection = [owner feedCollectionView];
            if (ks999_isClass(collection, "KSGeminiSwipeCollectionView") && [mortise collectionView] == collection &&
                ks999_isClass(config, "KSGeminiMortiseVCConfig") && [config adjustCollectionViewHeightForBottomBar] &&
                [config useCustomHeightForCollectionView] == 0) scroll = collection;
        }
    }
    if (state.listRoot != root || state.listWrapper != wrapper || state.listViewport != scroll) ks999_clearFrames(state);
    NSArray<KS999ViewportFrame *> *frames = scroll ? ks999_listFrames(scroll, root, window, strip, state.frames, reactList) : nil;
    if (!frames) {
        ks999_clearFrames(state);
        return;
    }
    state.listRoot = root;
    state.listWrapper = wrapper;
    state.listViewport = scroll;
    for (KS999ViewportFrame *old in state.frames.reverseObjectEnumerator) {
        BOOL retained = NO;
        for (KS999ViewportFrame *current in frames) if (current.view == old.view) { retained = YES; break; }
        if (!retained) ks999_restoreFrame(old);
    }
    state.frames = frames;
    for (KS999ViewportFrame *record in frames.reverseObjectEnumerator) {
        UIView *v = record.view;
        if (v && v.superview == record.parent && !CGRectEqualToRect(v.frame, record.appliedFrame)) v.frame = record.appliedFrame;
    }
    ks999_applyScrollInset(state, scroll, CGRectGetHeight(strip));
}

// 商城只在原生计算内容根视图时取消已经确认的预留。
double ks999_mallBottomOffset(id page, double nativeOffset) {
    if (!NSThread.isMainThread || page != ks999_mallLayoutPage || !page) return nativeOffset;
    return ks999_mallOwnsBottomOffset(nativeOffset, ks999_mallLayoutBarHeight) ? 0 : nativeOffset;
}

static BOOL ks999_mallHostMatches(id container, id page, UIView *host) {
    if (!host || !ks999_isClass(page, "KSMNexPage") || !ks999_isClass(container, "KSMNexHomePageContainer") ||
        ![container respondsToSelector:@selector(nexFramePage)] || [container nexFramePage] != page ||
        ![container respondsToSelector:@selector(nexFrameViewController)]) return NO;
    UIViewController *nex = [container nexFrameViewController];
    return ks999_isClass(nex, "KSMNexViewController") && nex.viewIfLoaded == host &&
        [nex respondsToSelector:@selector(page)] && [nex page] == page;
}

void ks999_runMallRootLayout(id container, UIView *host, dispatch_block_t nativeLayout) {
    if (!NSThread.isMainThread) { nativeLayout(); return; }
    KS999ViewportState *state = objc_getAssociatedObject(container, &ks999_mallViewportKey);
    KS999KwaiCubeBottomBar *bar = state.bar;
    UIWindow *window = bar.window;
    id page = state.mallPage;
    CGRect strip = ks999_isBottomBarTransparentEnabled() && state.mallContainer == container &&
        state.mallHost == host && window && host.window == window && ks999_mallHostMatches(container, page, host)
        ? ks999_activeStrip(bar) : CGRectNull;
    UIViewController *owner = state.listOwner;
    BOOL apply = !CGRectIsNull(strip) && owner && ks999_selectedViewport(bar.rootVC, window, strip) == owner &&
        [host isDescendantOfView:owner.viewIfLoaded] && ks999_near(CGRectGetMaxY(ks999_rectForView(host, window)), CGRectGetMaxY(strip));
    id previousPage = ks999_mallLayoutPage;
    CGFloat previousHeight = ks999_mallLayoutBarHeight;
    ks999_mallLayoutPage = apply ? page : nil;
    ks999_mallLayoutBarHeight = apply ? CGRectGetHeight(strip) : 0;
    @try {
        nativeLayout();
        if (apply) state.mallApplied = YES;
    } @finally {
        ks999_mallLayoutPage = previousPage;
        ks999_mallLayoutBarHeight = previousHeight;
    }
}

static void ks999_clearMall(KS999ViewportState *state) {
    id container = state.mallContainer;
    id page = state.mallPage;
    UIView *host = state.mallHost;
    if (container && objc_getAssociatedObject(container, &ks999_mallViewportKey) == state)
        objc_setAssociatedObject(container, &ks999_mallViewportKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL restore = state.mallApplied;
    state.mallApplied = NO;
    state.mallContainer = nil;
    state.mallPage = nil;
    state.mallHost = nil;
    if (!restore) return;
    ks999_restoreScroll(state);
    if (ks999_mallHostMatches(container, page, host) && [container respondsToSelector:@selector(p_layoutRootForHost:)])
        [container p_layoutRootForHost:host];
}

static void ks999_findMallList(UIView *view, UIWindow *window, CGRect strip, NSUInteger *budget,
                              UIScrollView * __strong *match, BOOL *ambiguous, NSUInteger depth) {
    if (!view || !*budget || *ambiguous || depth > 8 || view.hidden || view.alpha <= 0.01) return;
    --*budget;
    if (ks999_isClass(view, "KSNexListView")) {
        CGRect area = ks999_rectForView(view, window);
        if (ks999_sameWidth(area, strip) && CGRectGetHeight(area) > 2 * CGRectGetHeight(strip) &&
            ks999_near(CGRectGetMaxY(area), CGRectGetMaxY(strip))) {
            if (*match) *ambiguous = YES;
            else *match = (UIScrollView *)view;
        }
        return;
    }
    if ([view isKindOfClass:UIScrollView.class] || ks999_isClass(view, "LNKContentView")) return;
    for (UIView *child in view.subviews) ks999_findMallList(child, window, strip, budget, match, ambiguous, depth + 1);
}

static void ks999_applyMall(KS999ViewportState *state, UIViewController *owner, UIWindow *window, CGRect strip) {
    id bridge = [owner respondsToSelector:@selector(mallBridge)] ? [owner mallBridge] : nil;
    UIViewController *nex = [bridge respondsToSelector:@selector(nexVC)] ? [bridge nexVC] : nil;
    id page = [bridge respondsToSelector:@selector(page)] ? [bridge page] : nil;
    id container = [nex respondsToSelector:@selector(pageContainer)] ? [nex pageContainer] : nil;
    UIView *host = nex.viewIfLoaded;
    if (!ks999_isClass(bridge, "KSMerchantMallNexContainerBridgePlug") || !ks999_mallHostMatches(container, page, host) ||
        !ks999_visibleView(host, window) || ![host isDescendantOfView:owner.viewIfLoaded] ||
        ![container respondsToSelector:@selector(p_layoutRootForHost:)]) {
        ks999_clearMall(state);
        return;
    }
    BOOL rebound = state.mallContainer != container || state.mallPage != page || state.mallHost != host;
    if (rebound) ks999_clearMall(state);
    if (rebound || !CGRectEqualToRect(strip, state.mallStrip)) {
        state.mallContainer = container;
        state.mallPage = page;
        state.mallHost = host;
        state.mallStrip = strip;
        objc_setAssociatedObject(container, &ks999_mallViewportKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [container p_layoutRootForHost:host];
    }
    if (!state.mallApplied) return;
    UIScrollView *scroll = nil;
    NSUInteger budget = 64;
    BOOL ambiguous = NO;
    ks999_findMallList(host, window, strip, &budget, &scroll, &ambiguous, 0);
    ks999_applyScrollInset(state, ambiguous || !budget ? nil : scroll, CGRectGetHeight(strip));
}

// 只在当前卡片原生控件排版时提供旧的有效底边。原始上下文值保持原样。
UIEdgeInsets ks999_playerControlInsets(id context, UIEdgeInsets nativeInsets) {
    if (NSThread.isMainThread && context && context == ks999_playerLayoutContext) {
        nativeInsets.bottom = ks999_playerBottomInset(nativeInsets.bottom, ks999_playerNativeHeight, ks999_playerFullHeight);
    }
    return nativeInsets;
}

typedef NS_ENUM(NSUInteger, KS999CommentViewportPhase) {
    KS999CommentClipped, KS999CommentConfigured, KS999CommentExpanded
};
static BOOL ks999_commentCloseFits(KS999ViewportState *state, KS999FeaturedCommentViewportClose *close,
                                   KS999CommentViewportPhase phase);

static KS999FeedViewport *ks999_expandedFeedForHost(UIView *host) {
    if (!host.window || !CGAffineTransformIsIdentity(host.transform)) return nil;
    UIView *cell = host.superview;
    if (!ks999_isClass(cell, "KSTBrowseTableViewCell")) return nil;
    UIScrollView *table = (UIScrollView *)cell.superview;
    if (!ks999_isClass(table, "KSGRBrowseTableView")) return nil;
    KS999FeedViewport *record = objc_getAssociatedObject(table, &ks999_feedViewportKey);
    KS999KwaiSlideBrowse *owner = record.owner;
    KS999KwaiCubeBottomBar *bar = record.bar;
    KS999KwaiSlideLayout *config = record.config;
    if (!record || record.restoredConfig || !owner || !bar || !config || record.table != table ||
        owner.tableView != table || owner.layoutConfig != config || host.window != bar.window ||
        !CGSizeEqualToSize(config.browseVCSize, record.appliedSize) ||
        !CGSizeEqualToSize(host.bounds.size, record.appliedSize) ||
        !CGSizeEqualToSize(table.bounds.size, record.appliedSize)) return nil;
    KS999ViewportState *state = objc_getAssociatedObject(bar, &ks999_viewportKey);
    KS999FeaturedCommentViewportClose *close = state.commentClose;
    const CGRect strip = ks999_activeStrip(bar);
    if (CGRectIsNull(strip)) {
        if (close.record == record && close.binding.host == host &&
            ks999_commentCloseFits(state, close, KS999CommentExpanded)) return record;
        return ks999_featuredSpeedViewportCanHoldForHost(state, record, host) ? record : nil;
    }
    if (ks999_selectedViewport(bar.rootVC, bar.window, strip) != owner ||
        !ks999_near(record.appliedSize.height - record.nativeSize.height, CGRectGetHeight(strip))) return nil;
    return record;
}

CGFloat ks999_livePreviewViewportExtensionForHost(UIView *host) {
    if (!NSThread.isMainThread || !ks999_isBottomBarTransparentEnabled() ||
        !ks999_isClass(host, "KSUnhittableView") || host.bounds.size.width >= host.bounds.size.height) return 0;
    UIViewController *embed = (UIViewController *)host.nextResponder;
    if (!ks999_isClass(embed, "KSTEmbedLiveViewController") || embed.viewIfLoaded != host ||
        ![embed respondsToSelector:@selector(isSmallScreenBrowsing)] ||
        ![embed respondsToSelector:@selector(isModeTypePreview)] ||
        ![embed respondsToSelector:@selector(isDetailLive)] ||
        [embed isSmallScreenBrowsing] || ![embed isModeTypePreview] || [embed isDetailLive]) return 0;
    KS999FeedViewport *record = ks999_expandedFeedForHost(host);
    KS999KwaiSlideBrowse *owner = record.owner;
    if (!record || !ks999_isClass(owner, "KSGRTabBarFeaturedBrowseViewController") ||
        embed.parentViewController != owner || !ks999_matchesPage(owner, 5, @"feature") ||
        !ks999_visibleView(host, record.bar.window)) return 0;
    KS999KwaiFeaturedTable *table = (KS999KwaiFeaturedTable *)record.table;
    if (![table respondsToSelector:@selector(currentIndex)] || ![table respondsToSelector:@selector(cellsOnTableView)]) return 0;
    KS999KwaiFeaturedCell *cell = (KS999KwaiFeaturedCell *)host.superview;
    if (![cell respondsToSelector:@selector(index)] || ![cell respondsToSelector:@selector(grootViewItem)]) return 0;
    NSUInteger matches = 0;
    for (KS999KwaiFeaturedCell *candidate in [table cellsOnTableView]) {
        if (ks999_isClass(candidate, "KSTBrowseTableViewCell") && candidate.superview == table && candidate.index == cell.index) {
            if (candidate != cell) return 0;
            matches++;
        }
    }
    if (matches != 1) return 0;
    id item = cell.grootViewItem;
    if (!ks999_isClass(item, "KSSLiveSlideViewItem") ||
        ![item respondsToSelector:@selector(feedLiveViewController)] || [item feedLiveViewController] != embed ||
        ![embed respondsToSelector:@selector(itemDelegate)] || [embed itemDelegate] != item ||
        ![embed respondsToSelector:@selector(liveFeed)] || ![item respondsToSelector:@selector(itemFeedInfo)]) return 0;
    id feed = [embed liveFeed];
    if (!ks999_isClass(feed, "KSLiveFeed") || [item itemFeedInfo] != feed) return 0;
    const CGRect area = ks999_rectForView(host, record.bar.window);
    const CGRect tableArea = ks999_rectForView(table, record.bar.window);
    if (!ks999_sameWidth(area, tableArea) ||
        !ks999_liveCellCanPrepare(cell.index, table.currentIndex,
            CGRectGetMinY(area) - CGRectGetMinY(tableArea), table.bounds.size.height)) return 0;
    return record.appliedSize.height - record.nativeSize.height;
}

static BOOL ks999_videoZooming(UIViewController *detail) {
    return [detail respondsToSelector:@selector(isVideoZoomingModeUsed)] && [detail isVideoZoomingModeUsed];
}

static KS999FeedViewport *ks999_playerViewport(id manager, id context) {
    if (!ks999_isClass(context, "KSTangramSlideLayoutContext") ||
        ![context respondsToSelector:@selector(containerView)]) return nil;
    UIView *host = [context containerView];
    if (!ks999_isClass(host, "KSSlideEventInterceptView")) return nil;
    UIViewController *detail = (UIViewController *)host.nextResponder;
    if (!ks999_isClass(detail, "KSTabBarNewSlideFeedViewController") || detail.viewIfLoaded != host ||
        ![detail respondsToSelector:@selector(layoutManager)] || [detail layoutManager] != manager ||
        ks999_videoZooming(detail)) return nil;
    return ks999_expandedFeedForHost(host);
}

void ks999_runPlayerControlsLayout(id manager, dispatch_block_t nativeLayout) {
    if (!NSThread.isMainThread) { nativeLayout(); return; }
    id context = [manager respondsToSelector:@selector(context)] ? [manager context] : nil;
    if (manager == ks999_playerLayoutManager && context && context == ks999_playerLayoutContext) {
        nativeLayout();
        return;
    }
    KS999FeedViewport *record = ks999_isBottomBarTransparentEnabled() ? ks999_playerViewport(manager, context) : nil;
    if (!record && !ks999_playerLayoutContext) { nativeLayout(); return; }
    id previousManager = ks999_playerLayoutManager;
    id previousContext = ks999_playerLayoutContext;
    const CGFloat previousNative = ks999_playerNativeHeight;
    const CGFloat previousFull = ks999_playerFullHeight;
    ks999_playerLayoutManager = record ? manager : nil;
    ks999_playerLayoutContext = record ? context : nil;
    ks999_playerNativeHeight = record ? record.nativeSize.height : 0;
    ks999_playerFullHeight = record ? record.appliedSize.height : 0;
    @try {
        nativeLayout();
    } @finally {
        ks999_playerLayoutManager = previousManager;
        ks999_playerLayoutContext = previousContext;
        ks999_playerNativeHeight = previousNative;
        ks999_playerFullHeight = previousFull;
    }
}

void ks999_restoreAdPlayerControls(UIViewController *detail) {
    if (!NSThread.isMainThread || !detail) return;
    KS999AdControlAnchor *state = objc_getAssociatedObject(detail, &ks999_adControlAnchorKey);
    if (!state) return;
    NSLayoutConstraint *constraint = state.constraint;
    [state.viewport.adDetails removeObject:detail];
    objc_setAssociatedObject(detail, &ks999_adControlAnchorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (constraint && constraint.constant == state.appliedConstant) constraint.constant = state.nativeConstant;
}

static NSLayoutConstraint *ks999_adControlAnchor(UIViewController *detail, UIView *host) {
    id actor = [detail respondsToSelector:@selector(layoutActor)] ? [detail layoutActor] : nil;
    if (!ks999_isClass(actor, "KSAdDetailLayoutActor") ||
        ![actor respondsToSelector:@selector(actorManager)] || ![detail respondsToSelector:@selector(actorManager)] ||
        ![actor actorManager] || [actor actorManager] != [detail actorManager] ||
        ![actor respondsToSelector:@selector(layoutManager)] || ![actor respondsToSelector:@selector(mostBottomLayoutGuide)]) return nil;
    id manager = [actor layoutManager];
    id guide = [actor mostBottomLayoutGuide];
    if (!ks999_isClass(manager, "KSAdDetailLayoutManager") || ![manager respondsToSelector:@selector(view)] ||
        !ks999_isClass(guide, "KwaiAdLayoutGuide") || ![guide respondsToSelector:@selector(view)] ||
        ![guide respondsToSelector:@selector(layoutElement)] || !ks999_isClass([guide layoutElement], "KSAdBottomComponent")) return nil;
    UIView *container = [manager view];
    UIView *anchor = [guide view];
    if (container.superview != host || anchor.superview != container) return nil;
    CGRect bounds = [container convertRect:container.bounds toView:host];
    if (!ks999_sameWidth(bounds, host.bounds) || !ks999_near(CGRectGetMaxY(bounds), CGRectGetMaxY(host.bounds))) return nil;
    NSLayoutConstraint *match = nil;
    for (NSLayoutConstraint *constraint in container.constraints) {
        if (constraint.firstItem != anchor || constraint.secondItem != container || !constraint.active ||
            constraint.firstAttribute != NSLayoutAttributeBottom || constraint.secondAttribute != NSLayoutAttributeBottom ||
            constraint.relation != NSLayoutRelationEqual || constraint.multiplier != 1) continue;
        if (match) return nil;
        match = constraint;
    }
    return match;
}

void ks999_updateAdPlayerControls(UIViewController *detail) {
    if (!NSThread.isMainThread || !detail) return;
    UIView *host = detail.viewIfLoaded;
    KS999FeedViewport *record = nil;
    if (ks999_isBottomBarTransparentEnabled() && ks999_isClass(detail, "KSAdTabBarFeedViewController") &&
        ks999_isClass(host, "KSUIEventInterceptView") &&
        host.nextResponder == detail && !ks999_videoZooming(detail)) record = ks999_expandedFeedForHost(host);
    NSLayoutConstraint *constraint = record ? ks999_adControlAnchor(detail, host) : nil;
    KS999AdControlAnchor *state = objc_getAssociatedObject(detail, &ks999_adControlAnchorKey);
    if (state && (!constraint || state.viewport != record || state.constraint != constraint)) {
        ks999_restoreAdPlayerControls(detail);
        state = nil;
    }
    if (!constraint) return;
    const CGFloat current = constraint.constant;
    const CGFloat native = state && current == state.appliedConstant ? state.nativeConstant : current;
    const CGFloat target = ks999_adControlAnchorConstant(native, record.nativeSize.height, record.appliedSize.height);
    if (target == native) {
        ks999_restoreAdPlayerControls(detail);
        return;
    }
    // 只调整控件共用的底边约束，位置与点击区域一起交给原生排版。
    if (!state) {
        state = [KS999AdControlAnchor new];
        state.viewport = record;
        state.constraint = constraint;
        objc_setAssociatedObject(detail, &ks999_adControlAnchorKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!record.adDetails) record.adDetails = [NSHashTable weakObjectsHashTable];
        [record.adDetails addObject:detail];
    }
    state.nativeConstant = native;
    state.appliedConstant = target;
    if (current != target) constraint.constant = target;
}

static void ks999_refreshFeedControls(UIView *view, UIViewController *detail) {
    if (ks999_isClass(view, "KSSlideEventInterceptView") &&
        ks999_isClass(detail, "KSTabBarNewSlideFeedViewController") &&
        [detail respondsToSelector:@selector(layoutManager)]) {
        id manager = [detail layoutManager];
        id context = [manager respondsToSelector:@selector(context)] ? [manager context] : nil;
        if (ks999_playerViewport(manager, context) &&
            [manager respondsToSelector:@selector(iterateToUpdateViewFrames)]) [manager iterateToUpdateViewFrames];
        [view setNeedsLayout];
    } else if (ks999_isClass(view, "KSUIEventInterceptView") &&
               ks999_isClass(detail, "KSAdTabBarFeedViewController")) {
        ks999_updateAdPlayerControls(detail);
        [view setNeedsLayout];
    }
}

static void ks999_resizeFeed(KS999KwaiSlideBrowse *owner, UIScrollView *table, CGSize size,
                             KS999FeaturedCommentViewportClose *close) {
    [owner updateFrameForTransitionToSize:size];
    if (close) {
        KS999ViewportState *state = objc_getAssociatedObject(close.record.bar, &ks999_viewportKey);
        if (close.current && close.current() &&
            (CGSizeEqualToSize(size, close.record.nativeSize) ||
             ks999_commentCloseFits(state, close, KS999CommentExpanded)))
            ks999_refreshFeedControls(close.binding.host, close.binding.detail);
        return;
    }
    if (![table respondsToSelector:@selector(cellsOnTableView)]) return;
    for (UIView *cell in [table cellsOnTableView]) {
        if (!ks999_isClass(cell, "KSTBrowseTableViewCell") || cell.superview != table) continue;
        for (UIView *view in cell.subviews)
            ks999_refreshFeedControls(view, (UIViewController *)view.nextResponder);
    }
}

static BOOL ks999_legacyFeedReady(KS999KwaiSlideBrowse *owner, UIScrollView *table, KS999KwaiSlideLayout *config) {
    return ks999_isClass(table, "KSGRBrowseTableView") && ks999_isClass(config, "KSSlideBrowseLayoutConfig") &&
        [owner respondsToSelector:@selector(usesResizableBrowseLayout)] && !owner.usesResizableBrowseLayout &&
        [owner respondsToSelector:@selector(updatingBrowseLayout)] && !owner.updatingBrowseLayout &&
        [owner respondsToSelector:@selector(updateFrameForTransitionToSize:)] &&
        [config respondsToSelector:@selector(setBrowseVCSize:)] && [config respondsToSelector:@selector(padSolidBottomBar)] &&
        !config.padSolidBottomBar && !table.tracking && !table.dragging && !table.decelerating;
}

static BOOL ks999_longPressSpeedState(id detail, BOOL *available) {
    if (available) *available = NO;
    if (!detail) return NO;
    Method method = class_getInstanceMethod(object_getClass(detail), @selector(kmpIsBeginLongPressSpeed));
    if (!method || method_getNumberOfArguments(method) != 2 ||
        strcmp(method_getTypeEncoding(method), "B16@0:8")) return NO;
    if (available) *available = YES;
    return [(KS999KwaiFeaturedDetail *)detail kmpIsBeginLongPressSpeed];
}

// Resolve the current video card without changing layout. Every returned
// field is a physical/logical identity used by both anchor capture and borrow.
static KS999FeaturedCommentBinding *ks999_resolveFeaturedFeedBinding(
    KS999FeedViewport *record, id *itemOut, unsigned long long *indexOut) {
    if (itemOut) *itemOut = nil;
    if (indexOut) *indexOut = 0;
    if (!record || record.restoredConfig) return nil;
    KS999KwaiSlideBrowse *owner = record.owner;
    KS999KwaiCubeBottomBar *bar = record.bar;
    KS999KwaiSlideLayout *config = record.config;
    KS999KwaiFeaturedTable *table = (KS999KwaiFeaturedTable *)record.table;
    KS999KwaiCubeRoot *root = bar.rootVC;
    UIView *rootView = root.viewIfLoaded;
    UIView *page = owner.viewIfLoaded;
    UIWindow *window = bar.window;
    /* The home-tab browse page and the featured browse page share the same
     * table/cell/detail shape; the speed lease must work on either surface. */
    if ((!ks999_isClass(owner, "KSGRTabBarFeaturedBrowseViewController") &&
         !ks999_isClass(owner, "KSGRTabBarBrowseViewController")) ||
        !ks999_isClass(bar, "KSCubeRFBottomBarView") ||
        !root || !ks999_isClass(root, "KSCubeRootViewController") || root.boxBarView != bar ||
        !ks999_isClass(table, "KSGRBrowseTableView") || !ks999_isClass(config, "KSSlideBrowseLayoutConfig") ||
        !window || bar.window != window || !rootView || rootView.window != window ||
        !page || page.window != window || !bar.superview || ![bar isDescendantOfView:rootView] ||
        ![page isDescendantOfView:rootView] || !ks999_visibleView(page, window) ||
        !ks999_visibleView(record.speedAnchor ? record.speedAnchor.barParent : bar.superview, window) ||
        root.selectedVC != owner || owner.tableView != table || table.window != window ||
        ![table isDescendantOfView:page] || owner.layoutConfig != config ||
        objc_getAssociatedObject(table, &ks999_feedViewportKey) != record ||
        ![table respondsToSelector:@selector(currentIndex)] ||
        ![table respondsToSelector:@selector(cellsOnTableView)]) return nil;

    const unsigned long long index = table.currentIndex;
    KS999KwaiFeaturedCell *cell = nil;
    NSArray *cells = [table cellsOnTableView];
    if (![cells isKindOfClass:NSArray.class]) return nil;
    for (KS999KwaiFeaturedCell *candidate in cells) {
        if (!ks999_isClass(candidate, "KSTBrowseTableViewCell") || candidate.superview != table ||
            candidate.index != index) continue;
        if (cell) return nil;
        cell = candidate;
    }
    if (!cell || ![cell respondsToSelector:@selector(grootViewItem)]) return nil;
    KS999KwaiFeaturedItem *item = cell.grootViewItem;
    if (!ks999_isClass(item, "KSGRTabBarFeedDetailViewItem") ||
        ![item respondsToSelector:@selector(viewController)] || item.layoutConfig != config ||
        item.viewController == nil) return nil;
    KS999KwaiFeaturedDetail *detail = (KS999KwaiFeaturedDetail *)item.viewController;
    UIView *host = detail.viewIfLoaded;
    if (!ks999_isClass(detail, "KSTabBarNewSlideFeedViewController") ||
        detail.parentViewController != owner || detail.layoutConfig != config ||
        !host || !ks999_isClass(host, "KSSlideEventInterceptView") || host.superview != cell ||
        host.nextResponder != detail || host.window != window || !ks999_visibleView(host, window) ||
        !CGAffineTransformIsIdentity(host.transform) ||
        ![detail respondsToSelector:@selector(photoComponent)] ||
        ![detail respondsToSelector:@selector(viewModel)] ||
        ![detail respondsToSelector:@selector(updatingContentLayout)] ||
        ![detail respondsToSelector:@selector(isInZoomInCleanScreenMode)] ||
        ![detail respondsToSelector:@selector(isInCommentVideoZoomingMode)] ||
        ![detail respondsToSelector:@selector(isVideoZoomingModeUsed)]) return nil;

    KS999KwaiPhotoComponent *photo = detail.photoComponent;
    id model = [(KS999KwaiFollowDetail *)detail viewModel];
    KS999KwaiVideoFeed *feed = photo.feed;
    UIView *media = photo.view;
    if (!ks999_isClass(photo, "KSTabBarFeedPhotoComponent") ||
        photo.feedDetailViewController != detail || !model || !feed || !media ||
        !ks999_isClass(model, "KSFeedViewModel") || !ks999_isClass(feed, "KSFeed") ||
        ![model respondsToSelector:@selector(feed)] || [model feed] != feed ||
        ![feed respondsToSelector:@selector(isVideo)] || !feed.isVideo ||
        ![feed respondsToSelector:@selector(isImage)] || feed.isImage ||
        ![feed respondsToSelector:@selector(isLivePhoto)] || feed.isLivePhoto ||
        ![feed respondsToSelector:@selector(isPanoramicVideo)] || feed.isPanoramicVideo ||
        ![feed respondsToSelector:@selector(kIsAd)] || [feed kIsAd] ||
        media.superview != host || media.window != window ||
        !CGAffineTransformIsIdentity(media.transform)) return nil;

    if (itemOut) *itemOut = item;
    if (indexOut) *indexOut = index;
    KS999FeaturedCommentBinding *binding = [KS999FeaturedCommentBinding new];
    binding.detail = (id)detail;
    binding.selected = owner;
    binding.root = root;
    binding.bar = bar;
    binding.barParent = bar.superview;
    binding.rootView = rootView;
    binding.page = page;
    binding.parent = page.superview;
    binding.host = host;
    binding.hostParent = host.superview;
    binding.media = media;
    binding.table = table;
    binding.cell = cell;
    binding.photo = photo;
    binding.config = config;
    binding.model = model;
    binding.feed = feed;
    binding.window = window;
    return binding;
}


static BOOL ks999_speedSameBinding(KS999FeaturedCommentBinding *a, KS999FeaturedCommentBinding *b) {
    return a && b && a.detail == b.detail && a.selected == b.selected && a.root == b.root &&
        a.rootView == b.rootView && a.bar == b.bar && a.barParent == b.barParent &&
        a.page == b.page && a.parent == b.parent && a.host == b.host &&
        a.hostParent == b.hostParent && a.media == b.media && a.table == b.table &&
        a.cell == b.cell && a.photo == b.photo && a.config == b.config &&
        a.model == b.model && a.feed == b.feed && a.window == b.window;
}

static void ks999_clearSpeedAnchor(KS999FeedViewport *record) {
    record.speedAnchor = nil;
    record.speedItem = nil;
    record.speedIndex = 0;
}

static BOOL ks999_featuredSpeedViewportLeaseEligibleForRecord(
    KS999ViewportState *state, KS999FeedViewport *record, KS999FeaturedCommentBinding *current,
    id item, unsigned long long index, BOOL hiddenBar) {
    if (!state || !record || !current || !item || !record.bar || !record.owner ||
        !record.table || !record.config) return NO;
    KS999FeaturedCommentBinding *anchor = record.speedAnchor;
    const BOOL sameBinding = !hiddenBar || ks999_speedSameBinding(anchor, current);
    BOOL getterAvailable = NO;
    const BOOL longPressSpeed = ks999_longPressSpeedState(current.detail, &getterAvailable);
    KS999KwaiFeaturedDetail *detail = (KS999KwaiFeaturedDetail *)current.detail;
    KS999KwaiFollowDetail *followDetail = (KS999KwaiFollowDetail *)current.detail;
    KS999KwaiVideoFeed *feed = (KS999KwaiVideoFeed *)current.feed;
    KS999ViewportSize nativeSize = ks999_policySize(record.nativeSize);
    KS999ViewportSize fullSize = ks999_policySize(record.appliedSize);
    KS999FeaturedSpeedViewportFacts facts = {0};
    facts.enabled = ks999_isBottomBarTransparentEnabled();
    facts.barHidden = hiddenBar;
    facts.longPressSpeed = longPressSpeed;
    facts.speedGetterAvailable = getterAvailable;
    facts.hasLease = state.feeds && [state.feeds objectForKey:record.owner] == record;
    facts.restored = record.restoredConfig;
    facts.sameBar = current.bar == record.bar && sameBinding && (!hiddenBar || (anchor && anchor.bar == current.bar));
    facts.sameOwner = current.selected == record.owner &&
        (!hiddenBar || (anchor && anchor.selected == current.selected));
    facts.sameTable = current.table == record.table && (!hiddenBar || (anchor && anchor.table == current.table));
    facts.sameConfig = current.config == record.config && (!hiddenBar || (anchor && anchor.config == current.config));
    facts.tableAssociation = objc_getAssociatedObject(record.table, &ks999_feedViewportKey) == record;
    facts.tableUntransformed = CGAffineTransformIsIdentity(record.table.transform);
    facts.selectedOwner = current.root && current.root.selectedVC == record.owner;
    facts.sameWindow = current.window && current.window == record.bar.window &&
        current.page.window == current.window && current.rootView.window == current.window &&
        (!hiddenBar || (anchor && anchor.window == current.window));
    facts.sameParents = current.barParent == record.bar.superview && current.parent == current.page.superview &&
        current.hostParent == current.cell && (!hiddenBar ||
        (anchor && anchor.barParent == current.barParent && anchor.parent == current.parent &&
         anchor.hostParent == current.hostParent));
    facts.sameItem = !hiddenBar || (anchor && record.speedItem == item);
    facts.sameModel = current.model && (!hiddenBar || (anchor && anchor.model == current.model));
    facts.sameFeed = current.feed && (!hiddenBar || (anchor && anchor.feed == current.feed));
    facts.sameCell = current.cell && (!hiddenBar || (anchor && anchor.cell == current.cell));
    facts.sameDetail = current.detail && (!hiddenBar || (anchor && anchor.detail == current.detail));
    facts.sameHost = current.host && (!hiddenBar || (anchor && anchor.host == current.host));
    facts.sameIndex = !hiddenBar || (anchor && record.speedIndex == index);
    facts.sameBarHeight = isfinite(record.appliedSize.height) && isfinite(record.nativeSize.height) &&
        isfinite(record.config.bottomTabBarHeight) &&
        fabs((record.appliedSize.height - record.nativeSize.height) - record.config.bottomTabBarHeight) <= 1e-6;
    facts.cleanScreenMode = detail.isInZoomInCleanScreenMode;
    facts.ordinaryDetail = [detail respondsToSelector:@selector(updatingContentLayout)] &&
        [detail respondsToSelector:@selector(isInZoomInCleanScreenMode)] &&
        [detail respondsToSelector:@selector(isInCommentVideoZoomingMode)] &&
        !detail.updatingContentLayout &&
        !followDetail.isInCommentVideoZoomingMode && !ks999_videoZooming(detail);
    facts.video = [feed respondsToSelector:@selector(isVideo)] && feed.isVideo;
    facts.notImage = [feed respondsToSelector:@selector(isImage)] && !feed.isImage &&
        [feed respondsToSelector:@selector(isLivePhoto)] && !feed.isLivePhoto;
    facts.notAd = [feed respondsToSelector:@selector(kIsAd)] && ![feed kIsAd];
    facts.nativeSize = nativeSize;
    facts.fullSize = fullSize;
    facts.configuredSize = ks999_policySize(record.config.browseVCSize);
    facts.tableSize = ks999_policySize(record.table.bounds.size);
    facts.hostSize = ks999_policySize(current.host.bounds.size);
    facts.barHeight = record.config.bottomTabBarHeight;
    return ks999_featuredSpeedViewportLeaseEligible(facts);
}

static BOOL ks999_bindFeaturedSpeedAnchor(KS999ViewportState *state, KS999FeedViewport *record) {
    if (!state || !record || record.bar.hidden || state.commentClose) {
        ks999_clearSpeedAnchor(record);
        return NO;
    }
    id item = nil;
    unsigned long long index = 0;
    KS999FeaturedCommentBinding *current = ks999_resolveFeaturedFeedBinding(record, &item, &index);
    if (!ks999_featuredSpeedViewportLeaseEligibleForRecord(state, record, current, item, index, NO)) {
        // The getter can turn true one callback before the native bar hides.
        // Preserve only the already-matching anchor; do not capture a new one.
        if (current && record.speedAnchor && item == record.speedItem && index == record.speedIndex &&
            ks999_featuredSpeedViewportLeaseEligibleForRecord(state, record, current, item, index, YES)) return YES;
        ks999_clearSpeedAnchor(record);
        return NO;
    }
    record.speedAnchor = current;
    record.speedItem = item;
    record.speedIndex = index;
    return YES;
}

static BOOL ks999_featuredSpeedViewportCanHoldForHost(
    KS999ViewportState *state, KS999FeedViewport *record, UIView *host) {
    if (!state || !record || !host || !record.speedAnchor || state.commentClose || !record.bar.hidden ||
        record.speedAnchor.host != host) return NO;
    id item = nil;
    unsigned long long index = 0;
    KS999FeaturedCommentBinding *current = ks999_resolveFeaturedFeedBinding(record, &item, &index);
    return current && current.host == host &&
        ks999_featuredSpeedViewportLeaseEligibleForRecord(state, record, current, item, index, YES);
}

// Card identity is bound only after a visible, ordinary full lease is already
// applied. Hidden speed playback can borrow it but cannot create or resize one.
static void ks999_updateFeaturedSpeedAnchor(KS999ViewportState *state, KS999KwaiSlideBrowse *owner) {
    if (!state || !owner) return;
    KS999FeedViewport *record = [state.feeds objectForKey:owner];
    if (!record) return;
    ks999_bindFeaturedSpeedAnchor(state, record);
}
void ks999_requestFeaturedMediaUpdate(UIViewController *detail) {
    ks999_updateFollowDetail(detail);
    ks999_finishFeaturedViewportLayout(detail);
}

static void ks999_reconcileFeaturedMedia(KS999KwaiCubeBottomBar *bar) {
    KS999KwaiCubeRoot *root = bar.rootVC;
    if (![root respondsToSelector:@selector(selectedVC)]) return;
    KS999KwaiSlideBrowse *owner = (KS999KwaiSlideBrowse *)root.selectedVC;
    if (!ks999_isClass(owner, "KSGRTabBarFeaturedBrowseViewController")) return;
    KS999KwaiFeaturedTable *table = (KS999KwaiFeaturedTable *)owner.tableView;
    KS999KwaiSlideLayout *config = owner.layoutConfig;
    KS999FeedViewport *record = objc_getAssociatedObject(table, &ks999_feedViewportKey);
    if (!record || record.owner != owner || record.bar != bar || record.table != table || record.config != config) return;
    const BOOL restoring = record.restoredConfig;
    if (restoring == ks999_isBottomBarTransparentEnabled()) return;
    const CGRect strip = ks999_activeStrip(bar);
    if (CGRectIsNull(strip) || ks999_selectedViewport(root, bar.window, strip) != owner ||
        !ks999_legacyFeedReady(owner, table, config) || !ks999_visibleView(table, bar.window) ||
        ![table respondsToSelector:@selector(currentIndex)] || ![table respondsToSelector:@selector(cellsOnTableView)] ||
        !CGAffineTransformIsIdentity(table.transform)) return;
    const CGSize target = restoring ? record.nativeSize : record.appliedSize;
    const CGSize previous = restoring ? record.appliedSize : record.nativeSize;
    const CGRect area = ks999_rectForView(table, bar.window);
    if (!CGSizeEqualToSize(config.browseVCSize, target) || !CGSizeEqualToSize(table.bounds.size, target) ||
        !ks999_sameWidth(area, strip) || !ks999_near(CGRectGetMaxY(area), restoring ? CGRectGetMinY(strip) : CGRectGetMaxY(strip))) return;

    const unsigned long long index = table.currentIndex;
    KS999KwaiFeaturedCell *cell = nil;
    for (KS999KwaiFeaturedCell *candidate in [table cellsOnTableView]) {
        if (!ks999_isClass(candidate, "KSTBrowseTableViewCell") || candidate.superview != table ||
            candidate.index != index) continue;
        if (cell) return;
        cell = candidate;
    }
    KS999KwaiFeaturedItem *item = cell.grootViewItem;
    if (!ks999_isClass(item, "KSGRTabBarFeedDetailViewItem") || item.layoutConfig != config) return;
    KS999KwaiFeaturedDetail *detail = (KS999KwaiFeaturedDetail *)item.viewController;
    if (!ks999_isClass(detail, "KSTabBarNewSlideFeedViewController") || detail.layoutConfig != config ||
        detail.updatingContentLayout || detail.isInZoomInCleanScreenMode || ks999_videoZooming(detail)) return;
    UIView *host = detail.viewIfLoaded;
    if (!ks999_isClass(host, "KSSlideEventInterceptView") || host.superview != cell || host.nextResponder != detail ||
        !ks999_visibleView(host, bar.window) || !CGAffineTransformIsIdentity(host.transform) ||
        !CGSizeEqualToSize(host.bounds.size, target)) return;
    const CGRect hostFrame = ks999_rectForView(host, bar.window);
    if (!ks999_sameWidth(hostFrame, area) || !ks999_near(CGRectGetMinY(hostFrame), CGRectGetMinY(area))) return;

    KS999KwaiPhotoComponent *photo = detail.photoComponent;
    if (!ks999_isClass(photo, "KSTabBarFeedPhotoComponent") || photo.feedDetailViewController != detail ||
        ![photo respondsToSelector:@selector(resetComponentFrame)]) return;
    KS999KwaiVideoFeed *model = photo.feed;
    if (!ks999_isClass(model, "KSFeed") || !model.isVideo || model.isPanoramicVideo) return;
    UIView *media = photo.view;
    UIView *player = photo.playerView;
    KS999KwaiPhotoLayout *layout = photo.photoLayoutInfo;
    if (!ks999_isClass(layout, "KSSlideFeedPhotoLayoutInfo") || !layout.isFullScreenAdapted ||
        media.superview != host || !ks999_isClass(player, "KSVideoImageView") ||
        !CGAffineTransformIsIdentity(media.transform)) return;
    // 旧直连路径不读取分页属性；嵌套路径只接受当前 photo 自己的原生 pages。
    UIView *pages = player.superview != media && [photo respondsToSelector:@selector(photoPagesView)] ? photo.photoPagesView : nil;
    const BOOL exactPages = pages && object_getClass(pages) == objc_getClass("KSThanosPagesView");
    if (!ks999_featuredPlayerBelongsToMedia((__bridge const void *)media, (__bridge const void *)player.superview,
        (__bridge const void *)media.window, (__bridge const void *)player.window,
        (__bridge const void *)pages, exactPages ? (__bridge const void *)pages.superview : NULL,
        exactPages ? (__bridge const void *)pages.window : NULL, exactPages,
        exactPages && [player isDescendantOfView:pages])) return;
    const CGSize stored = layout.viewportContainerSize;
    const CGRect frame = layout.photoComponentFrame;
    if (!ks999_mediaViewportNeedsReset(target.width, target.height, previous.height, stored.width, stored.height) ||
        !ks999_near(CGRectGetMinX(frame), 0) || !ks999_near(CGRectGetMinY(frame), 0) ||
        !ks999_near(CGRectGetWidth(frame), stored.width) || !ks999_near(CGRectGetHeight(frame), stored.height) ||
        !ks999_near(CGRectGetHeight(media.bounds), stored.height) ||
        ![photo useSimplifyAdapt] || [photo useDuoContentLayout] || [photo useAdPhotoLayout] ||
        [photo useProfileStateLayout]) return;
    // 避免原生拒绝计算后又由布局回调反复触发。同一个未更新的布局只试一次。
    NSValue *attempt = objc_getAssociatedObject(layout, &ks999_failedFeaturedMediaLayoutKey);
    if (attempt && CGSizeEqualToSize(attempt.CGSizeValue, target)) return;
    [photo resetComponentFrame];
    KS999KwaiPhotoLayout *result = photo.photoLayoutInfo;
    if (ks999_isClass(result, "KSSlideFeedPhotoLayoutInfo") &&
        ks999_mediaViewportNeedsReset(target.width, target.height, previous.height,
                                      result.viewportContainerSize.width, result.viewportContainerSize.height))
        objc_setAssociatedObject(result, &ks999_failedFeaturedMediaLayoutKey, [NSValue valueWithCGSize:target],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static KS999ViewportSize ks999_policySize(CGSize size) {
    return (KS999ViewportSize){size.width, size.height};
}

// Identity is checked by the original comment binding, not a second object search.
// Clipped -> Configured -> Expanded separates a setter receipt from native reflow.
static BOOL ks999_commentCloseFits(KS999ViewportState *state, KS999FeaturedCommentViewportClose *close,
                                   KS999CommentViewportPhase phase) {
    KS999FeaturedCommentBinding *b = close.binding;
    KS999FeedViewport *record = close.record;
    if (!NSThread.isMainThread || !state || !b || !record || !close.current || !close.current() ||
        !ks999_isBottomBarTransparentEnabled() || state.bar != b.bar || record.bar != b.bar ||
        record.owner != b.selected || record.config != b.config || record.table != b.table ||
        !b.selected || !b.config || !b.table || !b.host || !b.media || !b.window ||
        objc_getAssociatedObject(b.table, &ks999_feedViewportKey) != record ||
        b.selected.layoutConfig != b.config || b.selected.tableView != b.table ||
        b.detail.updatingContentLayout || b.detail.isInZoomInCleanScreenMode ||
        ks999_videoZooming(b.detail) || b.detail.isInCommentVideoZoomingMode ||
        !ks999_legacyFeedReady(b.selected, b.table, b.config) ||
        ![b.config respondsToSelector:@selector(bottomTabBarHeight)] ||
        !CGAffineTransformIsIdentity(b.table.transform) || !CGAffineTransformIsIdentity(b.host.transform) ||
        !CGAffineTransformIsIdentity(b.media.transform)) return NO;
    const BOOL clipped = phase == KS999CommentClipped;
    KS999FeedViewport *mapped = [state.feeds objectForKey:b.selected];
    if (clipped ? !record.restoredConfig || mapped != nil : record.restoredConfig || mapped != record) return NO;
    CGRect strip = ks999_bottomStrip(b.bar, YES);
    if (CGRectIsNull(strip) || !CGRectEqualToRect(strip, close.strip) ||
        b.root.selectedVC != b.selected || !ks999_fillsStrip(b.selected, b.window, strip)) return NO;
    CGSize configured = b.config.browseVCSize;
    if (phase == KS999CommentConfigured) {
        if (!CGSizeEqualToSize(configured, record.appliedSize)) return NO;
        // The actual setter is full; table/host still await the native reflow.
        configured = record.nativeSize;
    }
    if (!ks999_featuredCommentViewportFits(ks999_policySize(record.nativeSize), ks999_policySize(record.appliedSize),
        b.config.bottomTabBarHeight, ks999_policySize(configured), ks999_policySize(b.table.bounds.size),
        ks999_policySize(b.host.bounds.size), ks999_policySize(b.media.bounds.size), phase == KS999CommentExpanded,
        b.table.clipsToBounds, b.host.clipsToBounds)) return NO;
    CGRect area = ks999_rectForView(b.table, b.window), host = ks999_rectForView(b.host, b.window);
    const CGFloat end = phase == KS999CommentExpanded ? CGRectGetMaxY(strip) : CGRectGetMinY(strip);
    return ks999_sameWidth(area, strip) && ks999_sameWidth(host, area) &&
        ks999_near(CGRectGetMinY(host), CGRectGetMinY(area)) && ks999_near(CGRectGetMaxY(area), end) && close.current();
}

KS999FeaturedCommentViewportClose *ks999_captureFeaturedCommentViewport(
    KS999FeaturedCommentBinding *binding, BOOL (^current)(void)) {
    if (!NSThread.isMainThread || !binding || !current || !current()) return nil;
    KS999ViewportState *state = objc_getAssociatedObject(binding.bar, &ks999_viewportKey);
    CGRect strip = ks999_activeStrip(binding.bar);
    if (!state || CGRectIsNull(strip)) return nil;
    KS999FeaturedCommentViewportClose *close = [KS999FeaturedCommentViewportClose new];
    close.binding = binding;
    close.record = objc_getAssociatedObject(binding.table, &ks999_feedViewportKey);
    close.strip = strip;
    close.current = current;
    // Open captures metadata only. It never changes native comment layout.
    return ks999_commentCloseFits(state, close, KS999CommentExpanded) ? close : nil;
}

// All full-height commits use this writer, including the early native close.
static BOOL ks999_expandFeed(KS999ViewportState *state, KS999FeedViewport *record,
                             KS999FeaturedCommentViewportClose *close) {
    if (close && !ks999_commentCloseFits(state, close, KS999CommentClipped)) return NO;
    if (!state.feeds) state.feeds = [NSMapTable weakToStrongObjectsMapTable];
    [state.feeds setObject:record forKey:record.owner];
    record.restoredConfig = NO;
    objc_setAssociatedObject(record.table, &ks999_feedViewportKey, record, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    record.config.browseVCSize = record.appliedSize;
    if (close && !ks999_commentCloseFits(state, close, KS999CommentConfigured)) return NO;
    ks999_resizeFeed(record.owner, record.table, record.appliedSize, close);
    return !close || ks999_commentCloseFits(state, close, KS999CommentExpanded);
}

static void ks999_restoreFeed(KS999ViewportState *state, KS999KwaiSlideBrowse *owner) {
    KS999FeedViewport *record = [state.feeds objectForKey:owner];
    KS999FeaturedCommentViewportClose *close = state.commentClose.record == record ? state.commentClose : nil;
    if (close) state.commentClose = nil;
    if (!record) return;
    ks999_clearSpeedAnchor(record);
    KS999KwaiSlideLayout *config = record.config;
    UIScrollView *table = record.table;
    const BOOL ownsConfigSize = config && !record.restoredConfig && CGSizeEqualToSize(config.browseVCSize, record.appliedSize);
    KS999KwaiSlideLayout *current = owner.layoutConfig;
    CGSize target = current ? current.browseVCSize : CGSizeZero;
    if (current == config && ownsConfigSize) target = record.nativeSize;
    const BOOL tableStillBound = table && owner.tableView == table && ks999_isClass(current, "KSSlideBrowseLayoutConfig");
    const BOOL needsReflow = tableStillBound && isfinite(target.width) && isfinite(target.height) &&
        target.width > 0 && target.height > 0 && !CGSizeEqualToSize(target, record.appliedSize) &&
        (CGSizeEqualToSize(table.bounds.size, record.appliedSize) ||
            (record.restoredConfig && CGSizeEqualToSize(table.bounds.size, target)));
    if (needsReflow && table.window && (table.tracking || table.dragging || table.decelerating || owner.updatingBrowseLayout)) return;
    for (UIViewController *detail in record.adDetails.allObjects) ks999_restoreAdPlayerControls(detail);
    const BOOL restoreFeaturedMedia = tableStillBound && current == config && (ownsConfigSize || record.restoredConfig) &&
        CGSizeEqualToSize(target, record.nativeSize) && ks999_isClass(owner, "KSGRTabBarFeaturedBrowseViewController");
    if (!restoreFeaturedMedia && table && objc_getAssociatedObject(table, &ks999_feedViewportKey) == record)
        objc_setAssociatedObject(table, &ks999_feedViewportKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (ownsConfigSize) config.browseVCSize = record.nativeSize;
    // 离窗先归还配置，回窗时再重排仍绑定的表格和分页位置。
    if (needsReflow && !table.window) {
        record.restoredConfig = YES;
        return;
    }
    [state.feeds removeObjectForKey:owner];
    // 恢复后的首卡也可能晚挂载。仅在同一表/配置还有效时保留恢复尺寸。
    if (restoreFeaturedMedia) record.restoredConfig = YES;
    if (needsReflow) {
        if (ks999_legacyFeedReady(owner, table, current) && (!close || (close.current && close.current())))
            ks999_resizeFeed(owner, table, target, close);
        else [owner.viewIfLoaded setNeedsLayout];
    }
}

static void ks999_applyFeed(KS999ViewportState *state, KS999KwaiSlideBrowse *owner, UIWindow *window, CGRect strip) {
    if (![owner respondsToSelector:@selector(layoutConfig)] || ![owner respondsToSelector:@selector(tableView)]) return;
    KS999KwaiSlideLayout *config = owner.layoutConfig;
    UIScrollView *table = owner.tableView;
    KS999FeedViewport *record = [state.feeds objectForKey:owner];
    if (record && (record.config != config || record.table != table)) {
        ks999_restoreFeed(state, owner);
        record = nil;
    }
    if (!ks999_legacyFeedReady(owner, table, config) || !ks999_visibleView(table, window) ||
        ![table isDescendantOfView:owner.viewIfLoaded] || !CGAffineTransformIsIdentity(table.transform)) return;
    const CGRect area = ks999_rectForView(table, window);
    const CGSize configured = config.browseVCSize;
    if (record && CGSizeEqualToSize(table.bounds.size, record.appliedSize) &&
        ks999_sameWidth(area, strip) && ks999_near(CGRectGetMaxY(area), CGRectGetMaxY(strip))) {
        if (record.restoredConfig && CGSizeEqualToSize(configured, record.nativeSize)) {
            ks999_expandFeed(state, record, nil);
        } else if (!CGSizeEqualToSize(configured, record.appliedSize)) {
            ks999_restoreFeed(state, owner);
        }
        return;
    }
    const CGFloat delta = ks999_viewportExtension(CGRectGetMaxY(area), CGRectGetMinY(strip), CGRectGetMaxY(strip));
    if (!delta || !ks999_sameWidth(area, strip) ||
        ![config respondsToSelector:@selector(bottomTabBarHeight)] ||
        !ks999_near(config.bottomTabBarHeight, CGRectGetHeight(strip))) {
        ks999_restoreFeed(state, owner);
        return;
    }
    const CGSize nativeSize = record && CGSizeEqualToSize(configured, record.appliedSize) ? record.nativeSize : configured;
    if (!CGSizeEqualToSize(nativeSize, table.bounds.size)) return;
    const CGSize fullSize = CGSizeMake(nativeSize.width, nativeSize.height + delta);
    if (!state.feeds) state.feeds = [NSMapTable weakToStrongObjectsMapTable];
    for (KS999KwaiSlideBrowse *other in state.feeds.keyEnumerator) {
        if (other != owner && [state.feeds objectForKey:other].config == config) return;
    }
    record = [KS999FeedViewport new];
    record.owner = owner;
    record.bar = state.bar;
    record.config = config;
    record.table = table;
    record.nativeSize = nativeSize;
    record.appliedSize = fullSize;
    // 旧分页读取 browseVCSize，并由原生更新器重排、重载和定位当前视频。
    ks999_expandFeed(state, record, nil);
}

void ks999_finishFeaturedCommentViewportClose(KS999FeaturedCommentViewportClose *close) {
    if (!NSThread.isMainThread || !close) return;
    KS999ViewportState *state = objc_getAssociatedObject(close.record.bar, &ks999_viewportKey);
    if (state.updating || close.attempted || !ks999_commentCloseFits(state, close, KS999CommentClipped)) return;
    close.attempted = YES;
    state.updating = YES;
    state.commentClose = close;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    BOOL accepted = NO;
    @try { accepted = ks999_expandFeed(state, close.record, close); }
    @finally {
        @try {
            if (!accepted && state.commentClose == close) {
                // Only the still-owned physical record is returned. A replacement
                // binding is never reflowed by the old close callback.
                if ([state.feeds objectForKey:close.record.owner] == close.record)
                    ks999_restoreFeed(state, close.record.owner);
                if (state.commentClose == close) state.commentClose = nil;
            }
        } @finally { state.updating = NO; [CATransaction commit]; }
    }
}

static void ks999_updateViewport(KS999KwaiCubeBottomBar *bar, KS999ViewportState *state) {
    if (state.updating) return;
    state.updating = YES;
    @try {
        CGRect strip = ks999_isBottomBarTransparentEnabled() ? ks999_activeStrip(bar) : CGRectNull;
        UIViewController *owner = CGRectIsNull(strip) ? nil : ks999_selectedViewport(bar.rootVC, bar.window, strip);
        KS999FeaturedCommentViewportClose *close = state.commentClose;
        const BOOL holdingClose = CGRectIsNull(strip) && bar.hidden &&
            ks999_commentCloseFits(state, close, KS999CommentExpanded);
        if (holdingClose) { strip = close.strip; owner = close.binding.selected; }

        // A hidden bar is never globally authorized. Only the same current card
        // may borrow its already-applied full lease while speed is active.
        BOOL holdingSpeed = NO;
        if (!holdingClose && CGRectIsNull(strip) && bar.hidden &&
            ks999_isBottomBarTransparentEnabled() && state.feeds) {
            KS999KwaiSlideBrowse *selected = [bar.rootVC respondsToSelector:@selector(selectedVC)]
                ? (KS999KwaiSlideBrowse *)bar.rootVC.selectedVC : nil;
            KS999FeedViewport *candidate = selected ? [state.feeds objectForKey:selected] : nil;
            UIView *host = candidate.speedAnchor.host;
            if (candidate && host && ks999_featuredSpeedViewportCanHoldForHost(state, candidate, host)) {
                holdingSpeed = YES;
                owner = candidate.owner;
            }
        }
        const BOOL mall = ks999_isClass(owner, "KSMerchantMallContainerViewController");
        const BOOL feed = ks999_isClass(owner, "KSGRTabBarBrowseViewController");
        if (!owner || state.listOwner != owner) {
            ks999_clearMall(state);
            ks999_clearFrames(state);
            state.listOwner = owner;
        }
        NSArray *previousFeeds = state.feeds.keyEnumerator.allObjects;
        for (KS999KwaiSlideBrowse *previous in previousFeeds) {
            if (!feed || previous != owner) ks999_restoreFeed(state, previous);
        }
        if (!holdingClose && state.commentClose == close) state.commentClose = nil;
        if (mall) ks999_applyMall(state, owner, bar.window, strip);
        else if (feed && !holdingSpeed) ks999_applyFeed(state, (KS999KwaiSlideBrowse *)owner, bar.window, strip);
        else if (owner && !holdingSpeed) ks999_applyList(state, owner, bar.window, strip);
        if (feed && !holdingClose && !holdingSpeed && !CGRectIsNull(strip))
            ks999_updateFeaturedSpeedAnchor(state, (KS999KwaiSlideBrowse *)owner);
        ks999_reconcileFeaturedMedia(bar);
        ks999_refreshLivePreviewControls();
    } @finally {
        state.updating = NO;
    }
}

// 原生布局结束时就处理精选分页与画面，避免把旧高度提交一帧后再异步补齐。
// 异步入口仍供页面切换和非视频页使用，两者共用同一状态和写入者。
void ks999_finishFeaturedViewportLayout(UIViewController *controller) {
    if (!NSThread.isMainThread || !controller.viewIfLoaded.window) return;
    KS999KwaiCubeRoot *root = nil;
    for (UIViewController *vc = controller; vc; vc = vc.parentViewController) {
        if (ks999_isClass(vc, "KSCubeRootViewController")) { root = (KS999KwaiCubeRoot *)vc; break; }
    }
    if (!root) {
        for (UIResponder *responder = controller.viewIfLoaded.superview; responder; responder = responder.nextResponder) {
            if (ks999_isClass(responder, "KSCubeRootViewController")) { root = (KS999KwaiCubeRoot *)responder; break; }
        }
    }
    if (![root respondsToSelector:@selector(boxBarView)] || ![root respondsToSelector:@selector(selectedVC)] ||
        !ks999_isClass(root.selectedVC, "KSGRTabBarFeaturedBrowseViewController")) return;
    KS999KwaiCubeBottomBar *bar = (KS999KwaiCubeBottomBar *)root.boxBarView;
    if (!ks999_isClass(bar, "KSCubeRFBottomBarView") || bar.window != controller.viewIfLoaded.window) return;
    KS999ViewportState *state = objc_getAssociatedObject(bar, &ks999_viewportKey);
    if (!state) {
        if (!ks999_isBottomBarTransparentEnabled()) return;
        state = [KS999ViewportState new];
        state.bar = bar;
        objc_setAssociatedObject(bar, &ks999_viewportKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (state.updating) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    @try { ks999_updateViewport(bar, state); }
    @finally { [CATransaction commit]; }
}

void ks999_requestViewportUpdate(KS999KwaiCubeBottomBar *bar) {
    if (!NSThread.isMainThread || !bar) return;
    KS999ViewportState *state = objc_getAssociatedObject(bar, &ks999_viewportKey);
    if (!state) {
        if (!bar.window || !ks999_isBottomBarTransparentEnabled()) return;
        state = [KS999ViewportState new];
        state.bar = bar;
        objc_setAssociatedObject(bar, &ks999_viewportKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (state.queued || state.updating) return;
    state.queued = YES;
    // 一轮布局只提交一次，执行时重新读取选中项与开关。
    __weak KS999KwaiCubeBottomBar *weakBar = bar;
    dispatch_async(dispatch_get_main_queue(), ^{
        state.queued = NO;
        ks999_updateViewport(weakBar, state);
    });
}

void ks999_requestViewportForController(UIViewController *controller) {
    if (!NSThread.isMainThread) return;
    for (UIViewController *vc = controller; vc; vc = vc.parentViewController) {
        if (!ks999_isClass(vc, "KSCubeRootViewController")) continue;
        KS999KwaiCubeRoot *root = (KS999KwaiCubeRoot *)vc;
        if ([root respondsToSelector:@selector(boxBarView)] && ks999_isClass(root.boxBarView, "KSCubeRFBottomBarView")) {
            ks999_requestViewportUpdate((KS999KwaiCubeBottomBar *)root.boxBarView);
        }
        return;
    }
}
