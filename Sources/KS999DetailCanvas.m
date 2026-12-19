#import "KS999FollowDetail.h"
#import "KS999Quicksilver.h"
#import "KS999DetailCanvasPolicy.h"
#import "KS999DetailLayoutPolicy.h"
#import "KS999DetailPresentationPolicy.h"
#import "KS999Config.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <string.h>

// 兼容既有接线函数名；旧Follow专用实现已移出Sources，只保留这一位写入协调者。
static char ks999_detailMediaKey, ks999_detailBarKey, ks999_detailRejectedKey;
static NSHashTable *ks999_detailPages, *ks999_detailPhotos, *ks999_detailBars;
static __weak id ks999_detailRestoring;
static NSUInteger ks999_detailBarNativeDepth;

@interface KS999DetailBinding : NSObject
@property (nonatomic, weak) KS999KwaiFollowBrowse *page;
@property (nonatomic, weak) KS999KwaiDetailContext *context;
@property (nonatomic, weak) KS999KwaiFollowDetail *detail;
@property (nonatomic, weak) KS999KwaiPhotoComponent *photo;
@property (nonatomic, weak) KS999KwaiSlideLayout *config;
@property (nonatomic, weak) id model;
@property (nonatomic, weak) id feed;
@property (nonatomic, weak) KS999KwaiFeaturedCell *cell;
@property (nonatomic, weak) UIScrollView *table;
@property (nonatomic, weak) UIView *host;
@property (nonatomic, weak) UIView *media;
@property (nonatomic, weak) UIView *player;
@property (nonatomic, weak) UIView *pagesView;
@property (nonatomic, weak) UIWindow *window;
@property (nonatomic) CGSize fullSize;
@property (nonatomic) double bottom;
@end
@implementation KS999DetailBinding
@end
@interface KS999DetailMediaState : NSObject
@property (nonatomic, strong) KS999DetailBinding *binding;
@property (nonatomic, weak) id info;
@property (nonatomic, copy) NSArray *controls;
@property (nonatomic) CGRect pagesFrame;
@property (nonatomic) CGRect photoFrame, mediaFrame, playerFrame;
@property (nonatomic) CGAffineTransform mediaTransform, playerTransform;
@end
@implementation KS999DetailMediaState
@end
@interface KS999DetailScope : NSObject
@property (nonatomic, strong) KS999DetailBinding *binding;
@property (nonatomic) bool consumed;
@property (nonatomic) BOOL normalized;
@end
@implementation KS999DetailScope
@end
static KS999DetailScope *ks999_detailScope;

static BOOL ks999_detailClass(id value, const char *name) {
    Class cls = objc_lookUpClass(name);
    return cls && value && [value isKindOfClass:cls];
}
static BOOL ks999_detailSize(CGSize a, CGSize b) {
    return ks999_detailCanvasNear(a.width,b.width) && ks999_detailCanvasNear(a.height,b.height);
}
static BOOL ks999_detailRect(CGRect a, CGRect b) {
    return ks999_detailSize(a.size,b.size) && ks999_detailCanvasNear(a.origin.x,b.origin.x) &&
        ks999_detailCanvasNear(a.origin.y,b.origin.y);
}
static void ks999_detailTrackPage(KS999KwaiFollowBrowse *page) {
    if (!ks999_detailPages) ks999_detailPages=[NSHashTable weakObjectsHashTable];
    [ks999_detailPages addObject:page];
}
static KS999KwaiFollowBrowse *ks999_detailPage(UIView *view) {
    for (UIResponder *r=view; r; r=r.nextResponder)
        if (ks999_detailClass(r,"KSGRTabBarBrowseViewController")) return (id)r;
    return nil;
}
static BOOL ks999_detailPageContext(KS999KwaiFollowBrowse *page) {
    if (!ks999_detailClass(page,"KSGRTabBarBrowseViewController") ||
        page.navigationController.topViewController!=page || page.presentedViewController ||
        page.navigationController.presentedViewController || page.updatingBrowseLayout) return NO;
    KS999KwaiDetailContext *ctx=page.factoryContext;
    KS999KwaiDetailComponentManager *manager=page.componentManager;
    if (!ks999_detailClass(ctx,"KSGrootComponentInitiateContext") || ctx.containerVC!=page ||
        ctx.layoutConfig!=page.layoutConfig || !ks999_detailClass(manager,"KSGRComponentManager") ||
        manager.context!=ctx || manager.delegate!=page || page.containerFactory.factoryContext!=ctx) return NO;
    UIView *root=page.viewIfLoaded; UIWindow *window=root.window; UIScrollView *table=page.tableView;
    return window && !root.hidden && root.alpha>.01 && root.bounds.size.width>2 && root.bounds.size.height>2 &&
        ks999_detailSize(root.bounds.size,window.bounds.size) &&
        ks999_detailClass(table,"KSGRBrowseTableView") && table.window==window &&
        [table isDescendantOfView:root] && ks999_detailSize(table.bounds.size,root.bounds.size) &&
        CGAffineTransformIsIdentity(root.transform) && CGAffineTransformIsIdentity(table.transform) &&
        ks999_detailClass(page.layoutConfig,"KSSlideBrowseLayoutConfig") &&
        ks999_detailSize(page.layoutConfig.browseVCSize,root.bounds.size);
}
static BOOL ks999_detailPageReady(KS999KwaiFollowBrowse *page) {
    return ks999_detailPageContext(page) && !page.usesResizableBrowseLayout &&
        page.viewIfLoaded.bounds.size.height>page.viewIfLoaded.bounds.size.width &&
        !page.layoutConfig.padSolidBottomBar;
}
static BOOL ks999_detailOrdinaryMedia(KS999KwaiPhotoComponent *photo, UIView *media) {
    KS999KwaiVideoFeed *feed=photo.feed;
    if (!ks999_detailClass(feed,"KSFeed") || feed.isPanoramicVideo || [feed kIsAd]) return NO;
    UIView *pages=photo.photoPagesView;
    BOOL album=(feed.isImage || feed.isLivePhoto) &&
        ks999_detailClass(pages,"KSThanosPagesView") && pages.window==media.window &&
        [pages isDescendantOfView:media];
    return (feed.isVideo || feed.isImage || feed.isLivePhoto || album) &&
        !feed.isPanoramicVideo && ![feed kIsAd];
}
static BOOL ks999_detailMediaModeAllowed(KS999KwaiPhotoComponent *photo, KS999KwaiFollowDetail *detail) {
    return ks999_detailClass(detail,"KSTabBarNewSlideFeedViewController") && detail.photoComponent==photo &&
        !detail.updatingContentLayout && !detail.isInZoomInCleanScreenMode && ![detail isVideoZoomingModeUsed] &&
        ![detail isInCommentVideoZoomingMode] && !detail.presentedViewController &&
        ![photo useDuoContentLayout] && ![photo useAdPhotoLayout] && ![photo useProfileStateLayout];
}
static KS999KwaiFeaturedCell *ks999_detailUniquePagingCell(NSArray *cells, UIScrollView *table, uint64_t index) {
    KS999KwaiFeaturedCell *match = nil;
    for (KS999KwaiFeaturedCell *candidate in cells) {
        if (!ks999_detailClass(candidate,"KSTBrowseTableViewCell") ||
            candidate.superview != table || candidate.index != index) continue;
        if (match) return nil;
        match = candidate;
    }
    return match;
}
static KS999DetailBinding *ks999_detailBinding(KS999KwaiPhotoComponent *photo) {
    if (!NSThread.isMainThread || !ks999_detailClass(photo,"KSTabBarFeedPhotoComponent")) return nil;
    KS999KwaiFollowDetail *detail=(id)photo.feedDetailViewController;
    if (!ks999_detailMediaModeAllowed(photo,detail)) return nil;
    UIView *host=detail.viewIfLoaded; KS999KwaiFeaturedCell *cell=(id)host.superview;
    UIScrollView *table=(id)cell.superview; KS999KwaiFollowBrowse *page=ks999_detailPage(table);
    if (!ks999_detailPageReady(page) || page.tableView!=table || detail.parentViewController!=page ||
        !ks999_detailClass(host,"KSSlideEventInterceptView") || !ks999_detailClass(cell,"KSTBrowseTableViewCell") ||
        !ks999_detailClass(cell.grootViewItem,"KSGRTabBarFeedDetailViewItem") ||
        [cell.grootViewItem viewController]!=detail || [cell.grootViewItem layoutConfig]!=page.layoutConfig ||
        detail.layoutConfig!=page.layoutConfig) return nil;
    KS999KwaiFeaturedTable *pager = (id)table;
    NSArray *cells = [table cellsOnTableView];
    if (![cells isKindOfClass:NSArray.class]) return nil;
    const uint64_t index = cell.index;
    const uint64_t currentIndex = pager.currentIndex;
    KS999KwaiFeaturedCell *anchor = ks999_detailUniquePagingCell(cells,table,currentIndex);
    KS999KwaiFeaturedCell *target = index == currentIndex ? anchor : ks999_detailUniquePagingCell(cells,table,index);
    if (!anchor || target != cell || anchor.window != host.window || cell.window != host.window) return nil;

    UIView *media=[photo view], *player=photo.playerView;
    const CGRect viewport = table.bounds;
    if (!media || media.superview!=host || !ks999_detailOrdinaryMedia(photo,media) ||
        [photo viewModel]!=detail.viewModel || [detail.viewModel feed]!=photo.feed ||
        !ks999_detailClass(detail.viewModel,"KSFeedViewModel") ||
        host.window!=page.viewIfLoaded.window || media.window!=host.window ||
        !ks999_detailSize(host.bounds.size,viewport.size)) return nil;
    const CGRect hostRect = [host convertRect:host.bounds toView:table];
    const CGRect anchorRect = [anchor convertRect:anchor.bounds toView:table];
    const CGRect cellRect = cell == anchor ? anchorRect : [cell convertRect:cell.bounds toView:table];
    if (!ks999_detailRect(hostRect,cellRect) || !ks999_detailSize(hostRect.size,viewport.size) ||
        !ks999_detailSize(anchorRect.size,viewport.size) ||
        !ks999_detailCanvasNear(hostRect.origin.x,viewport.origin.x) ||
        !ks999_detailCanvasNear(anchorRect.origin.x,viewport.origin.x)) return nil;
    KS999DetailPageGeometry geometry = {
        .index = index, .currentIndex = currentIndex, .anchorIndex = anchor.index,
        .hostTop = hostRect.origin.y, .anchorTop = anchorRect.origin.y,
        .tableTop = viewport.origin.y, .pageHeight = viewport.size.height,
        .dispatchingLifeCycle = [pager respondsToSelector:@selector(isDispatchingLifeCycle)] &&
            pager.isDispatchingLifeCycle,
    };
    if (!ks999_detailCanvasCanPrepareCell(geometry)) return nil;
    if (player && (![player isDescendantOfView:media] || player.window!=host.window)) return nil;
    KS999DetailBinding *b=[KS999DetailBinding new];
    b.page=page;b.context=page.factoryContext;b.detail=detail;b.photo=photo;b.config=page.layoutConfig;
    b.model=detail.viewModel;b.feed=photo.feed;b.cell=cell;b.table=table;b.host=host;b.media=media;
    b.player=player;b.pagesView=[photo photoPagesView];b.window=host.window;
    b.fullSize=host.bounds.size;b.bottom=page.layoutConfig.bottomTabBarHeight;
    ks999_detailTrackPage(page);return b;
}

// 控件仅作只读快照；不恢复frame或把UI冻结成旧数据。
@interface KS999DetailControlGeometry : NSObject
@property (nonatomic, weak) UIView *view;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic, weak) UIWindow *window;
@property (nonatomic) CGRect frame, bounds, windowFrame;
@property (nonatomic) CGAffineTransform transform;
@end
@implementation KS999DetailControlGeometry
@end
static NSArray *ks999_detailControls(KS999DetailBinding *b) {
    NSMutableArray *result=[NSMutableArray array];
    NSMutableArray *views=[NSMutableArray arrayWithArray:b.host.subviews];
    // 媒体子树里的文字/按钮也核屏幕坐标，但不把图像/视频/图集表面当UI冻结。
    NSMutableArray *pending=[NSMutableArray arrayWithArray:b.host.subviews];
    NSUInteger inspected=0;
    while (pending.count && inspected++<512) {
        UIView *node=pending.lastObject;[pending removeLastObject];
        if (([node isKindOfClass:UILabel.class] || [node isKindOfClass:UIControl.class]) &&
            ![views containsObject:node]) [views addObject:node];
        [pending addObjectsFromArray:node.subviews];
    }
    if (pending.count) return nil;
    for (NSString *name in @[@"pictureIcon",@"enterVerticalModeIcon",@"backButton",@"bottomControlView"]) {
        SEL s=NSSelectorFromString(name);
        Method m=class_getInstanceMethod(object_getClass(b.photo),s);
        if (!m || method_getNumberOfArguments(m)!=2) continue;
        char type[32]={0};method_getReturnType(m,type,sizeof(type));
        if (type[0]!='@') continue;
        id view=((id(*)(id,SEL))method_getImplementation(m))(b.photo,s);
        if ([view isKindOfClass:UIView.class] && view!=b.media && ![views containsObject:view]) [views addObject:view];
    }
    if (views.count>512) return nil;
    for (UIView *v in views) {
        if (v==b.media || v==b.player || v==b.pagesView) continue;
        KS999DetailControlGeometry *g=[KS999DetailControlGeometry new];
        if (!v.window) continue;
        if (v.window!=b.window) return nil;
        g.view=v;g.parent=v.superview;g.window=b.window;g.frame=v.frame;g.bounds=v.bounds;
        g.windowFrame=[v convertRect:v.bounds toView:b.window];g.transform=v.transform;[result addObject:g];
    }
    return result;
}
static BOOL ks999_detailControlsEqual(NSArray *controls) {
    if (!controls) return NO;
    for (KS999DetailControlGeometry *g in controls)
        if (!g.view || !g.window || g.view.window!=g.window || g.view.superview!=g.parent ||
            !ks999_detailRect(g.view.frame,g.frame) || !ks999_detailRect(g.view.bounds,g.bounds) ||
            !ks999_detailRect([g.view convertRect:g.view.bounds toView:g.window],g.windowFrame) ||
            !CGAffineTransformEqualToTransform(g.view.transform,g.transform)) return NO;
    return YES;
}
static BOOL ks999_detailSame(KS999DetailBinding *b) {
    return b && b.page && b.context && b.detail && b.photo && b.config && b.model && b.feed && b.host &&
        b.cell && b.table && b.media && b.window && b.page.factoryContext==b.context &&
        b.context.containerVC==b.page && b.context.layoutConfig==b.config && b.page.layoutConfig==b.config &&
        b.page.tableView==b.table && b.detail.parentViewController==b.page && b.detail.layoutConfig==b.config &&
        b.detail.photoComponent==b.photo && b.photo.feedDetailViewController==b.detail &&
        b.detail.viewModel==b.model && [b.photo viewModel]==b.model && [b.model feed]==b.feed &&
        b.photo.feed==b.feed && [b.photo view]==b.media && b.detail.viewIfLoaded==b.host &&
        b.host.superview==b.cell && b.cell.superview==b.table &&
        ks999_detailClass(b.cell.grootViewItem,"KSGRTabBarFeedDetailViewItem") &&
        [b.cell.grootViewItem viewController]==b.detail && [b.cell.grootViewItem layoutConfig]==b.config &&
        b.media.superview==b.host && b.photo.playerView==b.player && b.photo.photoPagesView==b.pagesView &&
        (!b.player || [b.player isDescendantOfView:b.media]) &&
        (!b.pagesView || [b.pagesView isDescendantOfView:b.media]) &&
        (!b.host.window || b.host.window==b.window);
}
static BOOL ks999_detailOwnsMedia(KS999DetailMediaState *s) {
    KS999DetailBinding *b=s.binding;
    return s && ks999_detailSame(b) && b.photo.photoLayoutInfo==s.info &&
        ks999_detailSize(b.photo.photoLayoutInfo.viewportContainerSize,b.fullSize) &&
        ks999_detailRect(b.photo.photoLayoutInfo.photoComponentFrame,s.photoFrame) &&
        ks999_detailRect(b.media.frame,s.mediaFrame) &&
        (!b.player || ks999_detailRect(b.player.frame,s.playerFrame)) &&
        (!b.pagesView || ks999_detailRect(b.pagesView.frame,s.pagesFrame)) &&
        CGAffineTransformEqualToTransform(b.media.transform,s.mediaTransform) &&
        (!b.player || CGAffineTransformEqualToTransform(b.player.transform,s.playerTransform));
}
static BOOL ks999_detailPagingInFlight(KS999DetailBinding *b) {
    if (!b || !ks999_detailClass(b.table,"KSGRBrowseTableView")) return NO;
    KS999KwaiFeaturedTable *table=(id)b.table;
    return table.tracking || table.dragging || table.decelerating ||
        table.isRepositioning || table.isFastAnimation;
}
static BOOL ks999_detailCellMatchesPagingTarget(KS999DetailBinding *b) {
    if (!b || !ks999_detailSame(b) || !ks999_detailPageReady(b.page) ||
        !ks999_detailMediaModeAllowed(b.photo,b.detail) || !ks999_detailOrdinaryMedia(b.photo,b.media) ||
        b.host.window!=b.window || b.media.window!=b.window || b.table.window!=b.window ||
        (b.player && b.player.window!=b.window) || (b.pagesView && b.pagesView.window!=b.window) ||
        !ks999_detailSize(b.fullSize,b.host.bounds.size) || !ks999_detailSize(b.fullSize,b.table.bounds.size) ||
        !ks999_detailCanvasNear(b.bottom,b.config.bottomTabBarHeight)) return NO;
    NSArray *cells=[b.table cellsOnTableView];
    if (![cells isKindOfClass:NSArray.class] || cells.count>32) return NO;
    uint64_t current=((KS999KwaiFeaturedTable *)b.table).currentIndex;
    uint64_t index=b.cell.index;
    uint64_t distance=index>current?index-current:current-index;
    if (distance>1 || ks999_detailUniquePagingCell(cells,b.table,index)!=b.cell) return NO;
    CGRect rect=[b.host convertRect:b.host.bounds toView:b.table];
    return ks999_detailCanvasNear(rect.origin.x,b.table.bounds.origin.x) &&
        isfinite(rect.origin.y) && fabs(rect.origin.y-b.table.bounds.origin.y)<=b.fullSize.height+.5;
}
static KS999DetailBinding *ks999_detailResolveLayoutBinding(id photo,
        KS999DetailBinding *current, KS999DetailMediaState *previous,
        BOOL enabled, KS999DetailLayoutAction *actionResult) {
    KS999DetailBinding *old=previous?previous.binding:nil;
    BOOL oldSame=old && old.photo==photo && ks999_detailSame(old);
    BOOL oldOwned=oldSame && ks999_detailOwnsMedia(previous);
    BOOL pageReady=oldSame && ks999_detailPageReady(old.page);
    BOOL paging=oldSame && ks999_detailPagingInFlight(old);
    BOOL sameTarget=oldSame && ks999_detailCellMatchesPagingTarget(old);
    KS999DetailBinding *rejected=objc_getAssociatedObject(photo,&ks999_detailRejectedKey);
    BOOL rejectedSame=rejected && ks999_detailSame(rejected) &&
        ((current && ks999_detailSize(rejected.fullSize,current.fullSize)) ||
         (oldSame && ks999_detailSize(rejected.fullSize,old.fullSize)));
    KS999DetailLayoutFacts facts={enabled,photo==ks999_detailRestoring,current!=nil,
        oldSame,oldOwned,pageReady,paging,sameTarget,rejectedSame};
    KS999DetailLayoutAction action=ks999_detailLayoutAction(facts);
    if (actionResult) *actionResult=action;
    if (action==KS999DetailLayoutCurrent) return current;
    if (action==KS999DetailLayoutRetained) return old;
    return nil;
}
static void ks999_detailForgetMediaState(id photo) {
    objc_setAssociatedObject(photo,&ks999_detailMediaKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [ks999_detailPhotos removeObject:photo];
}
static void ks999_detailNativeReset(KS999KwaiPhotoComponent *photo) {
    id previous=ks999_detailRestoring;ks999_detailRestoring=photo;
    @try { [photo resetComponentFrame]; } @finally { ks999_detailRestoring=previous; }
}
static void ks999_detailRestoreMedia(KS999KwaiPhotoComponent *photo) {
    KS999DetailMediaState *s=objc_getAssociatedObject(photo,&ks999_detailMediaKey);
    if (!s) return;
    BOOL restore=ks999_detailOwnsMedia(s);
    objc_setAssociatedObject(photo,&ks999_detailMediaKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [ks999_detailPhotos removeObject:photo];
    if (restore) ks999_detailNativeReset(photo);
}
void ks999_runFollowPhotoLayout(id value, dispatch_block_t nativeLayout) {
    if (!NSThread.isMainThread) { nativeLayout();return; }
    KS999DetailMediaState *old=objc_getAssociatedObject(value,&ks999_detailMediaKey);
    KS999DetailBinding *current=ks999_isBottomBarTransparentEnabled() && value!=ks999_detailRestoring ?
        ks999_detailBinding(value):nil;
    KS999DetailBinding *b=ks999_detailResolveLayoutBinding(value,current,old,
        ks999_isBottomBarTransparentEnabled(),NULL);
    NSArray *controls=b?ks999_detailControls(b):nil;
    KS999DetailScope *previous=ks999_detailScope,*scope=(b && controls)?[KS999DetailScope new]:nil;
    scope.binding=b;ks999_detailScope=scope;
    @try { nativeLayout(); } @finally { ks999_detailScope=previous; }
    if ((!scope || !scope.normalized) && b && old.binding.photo==value &&
        ks999_detailOwnsMedia(old)) return;
    ks999_detailForgetMediaState(value);
    if (!scope || !scope.normalized || !ks999_detailSame(b)) return;
    if (!ks999_detailControlsEqual(controls)) {
        objc_setAssociatedObject(value,&ks999_detailRejectedKey,b,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ks999_detailNativeReset(value);return;
    }
    if (!ks999_detailSize(b.photo.photoLayoutInfo.viewportContainerSize,b.fullSize)) return;
    KS999DetailMediaState *s=[KS999DetailMediaState new];s.binding=b;s.info=b.photo.photoLayoutInfo;
    s.photoFrame=b.photo.photoLayoutInfo.photoComponentFrame;s.mediaFrame=b.media.frame;
    s.playerFrame=b.player?b.player.frame:CGRectZero;s.pagesFrame=b.pagesView?b.pagesView.frame:CGRectZero;
    s.mediaTransform=b.media.transform;s.playerTransform=b.player?b.player.transform:CGAffineTransformIdentity;
    s.controls=controls;
    objc_setAssociatedObject(value,&ks999_detailMediaKey,s,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!ks999_detailPhotos) ks999_detailPhotos=[NSHashTable weakObjectsHashTable];
    [ks999_detailPhotos addObject:value];
}
id ks999_buildFollowPhotoConfig(id config,id model,id (^nativeBuilder)(void)) {
    KS999DetailScope *scope=NSThread.isMainThread?ks999_detailScope:nil;
    KS999DetailBinding *b=scope.binding;
    BOOL sameArguments=b && config==b.config && model==b.model;
    id result=nativeBuilder();
    if (ks999_quicksilverPhotoScopeActive()) {
        CGSize target=CGSizeZero;
        if (ks999_planQuicksilverPhotoInput(config,model,result,&target)) {
            // 仅扩大已证启动临时画布；底预留、透明模式及内容比例保持原生。
            KS999KwaiFollowMediaInput *input=result;
            input.slideVCSize=target;
        }
        return result;
    }
    if (!ks999_detailClass(result,"KSSlideFeedPhotoLayoutConfig") || !sameArguments ||
        !ks999_detailSame(b) || !scope || scope.consumed) return result;
    KS999KwaiFollowMediaInput *input=result;
    KS999DetailCanvasFacts f={ks999_isBottomBarTransparentEnabled(),NSThread.isMainThread,
        ks999_detailPageReady(b.page),ks999_detailOrdinaryMedia(b.photo,b.media),
        input.isTransparentBottomBar,input.isFullScreenPhone,b.fullSize.width,b.fullSize.height,
        input.slideVCSize.width,input.slideVCSize.height,b.bottom,input.feedBottomBarHeight};
    BOOL eligible=ks999_detailCanvasCanNormalize(f);
    bool consumed=scope.consumed;
    BOOL take=ks999_detailCanvasTakeInput(&consumed,sameArguments,eligible);
    if (take) {
        input.feedBottomBarHeight=0;
        scope.consumed=consumed;
        scope.normalized=YES;
    }
    return result;
}

// 单一底部表现状态；隐藏优先于透明，两偏好互不写入。
@interface KS999DetailBarProperty : NSObject
@property (nonatomic, weak) UIView *view;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic, strong) UIColor *nativeColor;
@property (nonatomic) BOOL nativeHidden, colorOwned, hiddenOwned, colorYielded, hiddenYielded;
@property (nonatomic) BOOL outerBackground;
@end
@implementation KS999DetailBarProperty
@end
@interface KS999DetailBarState : NSObject
@property (nonatomic, weak) KS999KwaiDetailBottom *component;
@property (nonatomic, weak) KS999KwaiFollowBrowse *page;
@property (nonatomic, weak) KS999KwaiDetailContext *context;
@property (nonatomic, weak) UIWindow *window;
@property (nonatomic, weak) UIView *input;
@property (nonatomic, weak) UIView *fake;
@property (nonatomic, weak) UIView *background;
@property (nonatomic, copy) NSArray<KS999DetailBarProperty *> *properties;
@property (nonatomic) BOOL updating;
@end
@implementation KS999DetailBarState
@end
static char ks999_detailInputOwnerKey;
static BOOL ks999_detailEqualColor(UIColor *a,UIColor *b) { return a==b || [a isEqual:b]; }
static KS999KwaiDetailBottom *ks999_detailBottomForInput(UIView *input) {
    KS999DetailBarState *saved=objc_getAssociatedObject(input,&ks999_detailInputOwnerKey);
    KS999KwaiFollowBrowse *page=ks999_detailPage(input);
    if (!page || !ks999_detailPageContext(page)) return nil;
    if (saved.component && saved.context==page.factoryContext && saved.component.fakeInputView==input &&
        saved.component.backgroundView==input.superview) return saved.component;
    id direct=page.containerFactory.bottomViewComponent;
    if (ks999_detailClass(direct,"KSGRMBottomViewComponent") && [direct fakeInputView]==input) return direct;
    // Milano组件表可有141项；只读真实NSArray、具体类型及双向context，不经NSProxy服务转发。
    NSArray *components=page.componentManager.components;
    if (![components isKindOfClass:NSArray.class] || components.count>512) return nil;
    KS999KwaiDetailBottom *match=nil;
    for (id c in components) {
        if (!ks999_detailClass(c,"KSGRMBottomViewComponent")) continue;
        KS999KwaiDetailBottom *candidate=c;
        if (candidate.factoryContext!=page.factoryContext || candidate.fakeInputView!=input ||
            candidate.backgroundView!=input.superview) continue;
        if (match) return nil;
        match=candidate;
    }
    return match;
}
static BOOL ks999_detailBottomOwnedByPage(KS999KwaiFollowBrowse *page, KS999KwaiDetailBottom *component) {
    if (!ks999_detailPageContext(page) || !ks999_detailClass(component,"KSGRMBottomViewComponent") ||
        component.factoryContext!=page.factoryContext) return NO;
    if (page.containerFactory.bottomViewComponent==component) return YES;
    NSArray *components=page.componentManager.components;
    if (![components isKindOfClass:NSArray.class] || components.count>512) return NO;
    unsigned matches=0;
    for (id c in components)
        if (c==component && ks999_detailClass(c,"KSGRMBottomViewComponent") &&
            [(KS999KwaiDetailBottom *)c factoryContext]==page.factoryContext) matches++;
    return matches==1;
}
// 只有清屏拖动需要底栏与底罩共用这一项授权。普通观看、分页和媒体几何不走此处。
static BOOL ks999_detailDragOwnerMatches(KS999KwaiDetailBottom *component,
        KS999KwaiFollowBrowse *page, KS999KwaiFollowDetail *detail) {
    if (!ks999_detailClass(component,"KSGRMBottomViewComponent") ||
        component.factoryContext!=page.factoryContext) return NO;
    SEL getters[]={@selector(currentViewController),@selector(detailViewController),@selector(currentFeed)};
    for (size_t i=0; i<sizeof(getters)/sizeof(getters[0]); i++) {
        Method getter=class_getInstanceMethod(object_getClass(component),getters[i]);
        char type[32]={0};
        if (!getter || method_getNumberOfArguments(getter)!=2) return NO;
        method_getReturnType(getter,type,sizeof(type));
        if (type[0]!='@') return NO;
    }
    return component.currentViewController==page && component.detailViewController==detail;
}
static KS999KwaiDetailBottom *ks999_detailDragBottom(KS999KwaiFollowBrowse *page,
        KS999KwaiFollowDetail *detail) {
    // 10129 的实际视频详情上 factory 直连为空，底栏在 manager 的组件表内。
    id direct=page.containerFactory.bottomViewComponent;
    if (ks999_detailDragOwnerMatches(direct,page,detail)) return direct;
    NSArray *components=page.componentManager.components;
    if (![components isKindOfClass:NSArray.class] || components.count>512) return nil;
    KS999KwaiDetailBottom *match=nil;
    for (id candidate in components) {
        if (!ks999_detailDragOwnerMatches(candidate,page,detail)) continue;
        if (match) return nil;
        match=candidate;
    }
    return match;
}
static BOOL ks999_detailAllowsCleanScreenDrag(KS999KwaiFollowDetail *detail,
        KS999KwaiDetailBottom *component, KS999KwaiFollowBrowse *page) {
    if (!detail || !page) return NO;
    Method dragGetter=class_getInstanceMethod(object_getClass(detail),@selector(kmpIsDragPlayProgress));
    Method speedGetter=class_getInstanceMethod(object_getClass(detail),@selector(kmpIsBeginLongPressSpeed));
    if (!dragGetter || strcmp(method_getTypeEncoding(dragGetter),"B16@0:8")) return NO;
    KS999DetailCleanScreenFacts facts={0};
    facts.cleanScreenMode=detail.isInZoomInCleanScreenMode;
    facts.dragProgress=[detail kmpIsDragPlayProgress];
    facts.speedGetterAvailable=speedGetter && !strcmp(method_getTypeEncoding(speedGetter),"B16@0:8");
    facts.longPressSpeed=facts.speedGetterAvailable && [detail kmpIsBeginLongPressSpeed];
    facts.transparentPreference=ks999_isBottomBarTransparentEnabled();
    facts.commentHiddenOff=!ks999_isCommentInputHiddenEnabled();
    if (!ks999_detailDragGesture(facts) || !ks999_detailPageContext(page)) return NO;

    // 输入路径已由 ReconcileBar 证明组件属于页面；底罩路径仅接受唯一的同页拥有者。
    if (!component) component=ks999_detailDragBottom(page,detail);
    if (!ks999_detailDragOwnerMatches(component,page,detail)) return NO;
    UIView *input=component.fakeInputView,*bg=component.backgroundView,*host=detail.viewIfLoaded;
    KS999KwaiCommentInput *fake=ks999_detailClass(input,"KSCommentFakeInputViewContainer")?
        (id)((KS999KwaiCommentInputContainer *)input).fakeView:nil;
    if (!ks999_detailClass(fake,"KSTabCommentFakeInputView") || fake.superview!=input ||
        !bg || input.superview!=bg || bg.superview!=component.containerView || !host) return NO;
    KS999KwaiPhotoComponent *photo=detail.photoComponent;
    if (!ks999_detailClass(photo,"KSTabBarFeedPhotoComponent")) return NO;
    KS999KwaiVideoFeed *feed=photo.feed;
    UIView *media=photo.view;
    if (!ks999_detailClass(feed,"KSFeed") || !feed.isVideo || [feed kIsAd] || feed.isPanoramicVideo ||
        !media || media.superview!=host || [photo useDuoContentLayout] || [photo useAdPhotoLayout] ||
        [photo useProfileStateLayout] || !ks999_detailClass(detail.viewModel,"KSFeedViewModel")) return NO;
    KS999KwaiFeaturedTable *table=(id)page.tableView;
    KS999KwaiFeaturedCell *cell=(id)host.superview;
    if (!ks999_detailClass(cell,"KSTBrowseTableViewCell") || cell.superview!=table ||
        !ks999_detailClass(cell.grootViewItem,"KSGRTabBarFeedDetailViewItem")) return NO;
    NSArray *cells=[table cellsOnTableView];
    if (![cells isKindOfClass:NSArray.class] || cells.count>32) return NO;
    UIWindow *window=page.viewIfLoaded.window;
    facts.uniqueCurrentCard=ks999_detailUniquePagingCell(cells,table,table.currentIndex)==cell &&
        [cell.grootViewItem viewController]==detail;
    facts.sameOwner=detail.parentViewController==page && photo.feedDetailViewController==detail;
    facts.sameContext=detail.layoutConfig==page.layoutConfig && [cell.grootViewItem layoutConfig]==page.layoutConfig;
    facts.sameWindow=window && host.window==window && input.window==window && media.window==window &&
        !host.hidden && host.alpha>.01 && ks999_detailCanvasNear([host convertRect:host.bounds toView:window].origin.y,0);
    facts.sameModel=[photo viewModel]==detail.viewModel && [detail.viewModel feed]==feed;
    facts.sameFeed=component.currentFeed==feed;
    facts.scrolling=table.dragging || table.decelerating || table.isRepositioning || table.isFastAnimation;
    facts.updatingContentLayout=detail.updatingContentLayout;
    facts.commentZoom=[detail isInCommentVideoZoomingMode];
    facts.videoZoom=[detail isVideoZoomingModeUsed];
    facts.presenting=detail.presentedViewController!=nil;
    facts.showingSlideComment=component.isShowingSlideCommentView;
    facts.commentPanel=fake.isCommentPanelScene;
    facts.voiceInput=fake.isVoiceInputState;
    facts.inputFirstResponder=[fake isFirstResponder];
    return ks999_detailCleanScreenDragAllowed(facts);
}
static BOOL ks999_detailBarSame(KS999DetailBarState *s) {
    KS999KwaiDetailBottom *c=s.component;
    return s && c && s.page && s.context && s.window && s.input && s.fake &&
        s.page.factoryContext==s.context && s.context.containerVC==s.page && c.factoryContext==s.context &&
        c.backgroundView==s.background && c.fakeInputView==s.input && c.backgroundView==s.input.superview &&
        ((KS999KwaiCommentInputContainer *)s.input).fakeView==s.fake && s.fake.superview==s.input &&
        [s.input isDescendantOfView:s.page.viewIfLoaded] && (!s.input.window || s.input.window==s.window);
}
static KS999DetailBarRestoreFacts ks999_detailBarRestoreFacts(KS999DetailBarState *s,
        KS999DetailBarProperty *p, BOOL valueOwned) {
    KS999KwaiDetailBottom *c=s.component;
    UIView *v=p.view;
    BOOL context=s.page && s.context && c && s.page.factoryContext==s.context &&
        s.context.containerVC==s.page && c.factoryContext==s.context;
    BOOL component=context && (p.outerBackground ? c.backgroundView==v : c.backgroundView==s.background);
    BOOL inputBinding=context && c.backgroundView==s.background && c.fakeInputView==s.input &&
        s.input && s.input.superview==s.background &&
        ks999_detailClass(s.input,"KSCommentFakeInputViewContainer") &&
        ((KS999KwaiCommentInputContainer *)s.input).fakeView==s.fake && s.fake && s.fake.superview==s.input;
    BOOL property=inputBinding && (v==s.input || v==s.fake ||
        v==((KS999KwaiCommentInput *)s.fake).contentBackgroundView ||
        v==((KS999KwaiCommentInput *)s.fake).underlineView);
    BOOL sameWindow=s.window && (!v.window || v.window==s.window);
    return (KS999DetailBarRestoreFacts){context,component,v && v.superview==p.parent,sameWindow,
        valueOwned,p.outerBackground || property,p.outerBackground};
}
static void ks999_detailRestoreProperties(KS999DetailBarState *s) {
    if (!s) return;
    for (KS999DetailBarProperty *p in s.properties) {
        UIView *v=p.view;
        if (!v) continue;
        BOOL ownColor=p.colorOwned && !p.colorYielded &&
            ks999_detailEqualColor(v.backgroundColor,UIColor.clearColor);
        KS999DetailBarRestoreFacts colorFacts=ks999_detailBarRestoreFacts(s,p,ownColor);
        if (p.colorOwned && ks999_detailCanRestoreBarProperty(colorFacts)) v.backgroundColor=p.nativeColor;
        BOOL ownHidden=p.hiddenOwned && !p.hiddenYielded && v.hidden;
        KS999DetailBarRestoreFacts hiddenFacts=ks999_detailBarRestoreFacts(s,p,ownHidden);
        if (p.hiddenOwned && ks999_detailCanRestoreBarProperty(hiddenFacts)) v.hidden=p.nativeHidden;
        p.colorOwned=NO;p.hiddenOwned=NO;
    }
}
static void ks999_detailPrepareNativeHidden(KS999DetailBarState *s) {
    if (!s) return;
    for (KS999DetailBarProperty *p in s.properties) {
        UIView *v=p.view;
        if (!p.hiddenOwned || !v) continue;
        BOOL ownHidden=!p.hiddenYielded && v.hidden;
        KS999DetailBarRestoreFacts facts=ks999_detailBarRestoreFacts(s,p,ownHidden);
        if (!ks999_detailCanRestoreBarProperty(facts)) { p.hiddenOwned=NO; continue; }
        v.hidden=p.nativeHidden;p.hiddenOwned=NO;
    }
}
static void ks999_detailRestoreBar(KS999KwaiDetailBottom *c) {
    KS999DetailBarState *s=objc_getAssociatedObject(c,&ks999_detailBarKey);
    if (!s) return;
    [UIView performWithoutAnimation:^{ ks999_detailRestoreProperties(s); }];
    if (objc_getAssociatedObject(s.input,&ks999_detailInputOwnerKey)==s)
        objc_setAssociatedObject(s.input,&ks999_detailInputOwnerKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(c,&ks999_detailBarKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [ks999_detailBars removeObject:c];
}
static KS999KwaiFollowDetail *ks999_detailCurrentDetail(KS999KwaiFollowBrowse *page) {
    if (!ks999_detailPageContext(page)) return nil;
    KS999KwaiFeaturedTable *table=(id)page.tableView;
    NSArray *cells=[table cellsOnTableView];
    if (![cells isKindOfClass:NSArray.class] || cells.count>32) return nil;
    KS999KwaiFeaturedCell *match=ks999_detailUniquePagingCell(cells,table,table.currentIndex);
    if (!ks999_detailClass(match.grootViewItem,"KSGRTabBarFeedDetailViewItem") ||
        [match.grootViewItem layoutConfig]!=page.layoutConfig) return nil;
    KS999KwaiFollowDetail *detail=(id)[match.grootViewItem viewController];
    UIView *host=detail.viewIfLoaded;
    if (!ks999_detailClass(detail,"KSTabBarNewSlideFeedViewController") ||
        detail.parentViewController!=page || detail.layoutConfig!=page.layoutConfig ||
        [detail isVideoZoomingModeUsed] || [detail isInCommentVideoZoomingMode] ||
        detail.isInZoomInCleanScreenMode || detail.updatingContentLayout ||
        !host || host.superview!=match || host.window!=page.viewIfLoaded.window) return nil;
    return detail;
}
static BOOL ks999_detailInputIdle(KS999KwaiFollowBrowse *page,
        KS999KwaiDetailBottom *c, KS999KwaiCommentInput *fake) {
    // 新版的打开通知标志在关闭后仍为真；用当前拥有者的真实显示/缩放状态，
    // 不改写原生评论状态，也不把所有底栏绑定到媒体是否允许全屏。
    SEL ownerGetters[] = {@selector(currentViewController), @selector(detailViewController)};
    for (NSUInteger i = 0; i < sizeof(ownerGetters) / sizeof(SEL); i++) {
        Method method = class_getInstanceMethod(object_getClass(c),ownerGetters[i]);
        char result[32] = {0};
        if (!method || method_getNumberOfArguments(method) != 2) return NO;
        method_getReturnType(method,result,sizeof(result));
        if (result[0] != '@') return NO;
    }
    KS999KwaiFollowDetail *detail = c.detailViewController;
    if (c.currentViewController != page ||
        !ks999_detailClass(detail,"KSTabBarNewSlideFeedViewController")) return NO;
    UIView *host = detail.viewIfLoaded;
    return detail.parentViewController == page && detail.layoutConfig == page.layoutConfig &&
        host && host.window && host.window == page.viewIfLoaded.window &&
        !detail.presentedViewController && !detail.updatingContentLayout &&
        ![detail isInCommentVideoZoomingMode] && ![detail isVideoZoomingModeUsed] &&
        !c.isShowingSlideCommentView && !fake.isCommentPanelScene && !fake.isVoiceInputState &&
        ![fake isFirstResponder] &&
        // 纯清屏仍不算空闲；只有真机验过的清屏+进度条拖动由共用策略放行。
        (!detail.isInZoomInCleanScreenMode || ks999_detailAllowsCleanScreenDrag(detail,c,page));
}
static void ks999_detailReconcileBar(KS999KwaiDetailBottom *c) {
    UIView *input=c.fakeInputView,*bg=c.backgroundView;
    KS999KwaiFollowBrowse *page=ks999_detailPage(input);
    KS999KwaiCommentInput *fake=ks999_detailClass(input,"KSCommentFakeInputViewContainer")?
        (id)((KS999KwaiCommentInputContainer *)input).fakeView:nil;
    if (!ks999_detailPageContext(page) || !ks999_detailBottomOwnedByPage(page,c) || !bg || input.superview!=bg ||
        !ks999_detailClass(fake,"KSTabCommentFakeInputView") || fake.superview!=input ||
        bg.superview!=c.containerView || input.window!=page.viewIfLoaded.window || !ks999_detailInputIdle(page,c,fake)) {
        ks999_detailRestoreBar(c);return;
    }
    ks999_detailTrackPage(page);
    // 确保整条栏只含该输入容器，不能把混合底部工具条一起藏掉。
    BOOL exclusive=bg.subviews.count==1 && bg.subviews.firstObject==input;
    KS999DetailBarMode mode=ks999_detailBarMode(YES,YES,ks999_isCommentInputHiddenEnabled(),
        ks999_isBottomBarTransparentEnabled(),exclusive);
    BOOL hide=mode==KS999DetailBarHidden, clear=mode==KS999DetailBarTransparent;
    KS999DetailBarState *s=objc_getAssociatedObject(c,&ks999_detailBarKey);
    if (s && (!ks999_detailBarSame(s) || s.input!=input || s.fake!=fake)) { ks999_detailRestoreBar(c);s=nil; }
    NSArray *views=@[bg,input,fake];
    NSMutableArray *targets=[views mutableCopy];
    for (UIView *v in @[fake.contentBackgroundView?:fake,fake.underlineView?:fake])
        if (v!=fake && v.superview==fake && ![targets containsObject:v]) [targets addObject:v];
    BOOL sameTargets=s && s.properties.count==targets.count;
    if (sameTargets) for (NSUInteger i=0;i<targets.count;i++) {
        KS999DetailBarProperty *p=s.properties[i];
        if (p.view!=targets[i] || p.parent!=[(UIView *)targets[i] superview]) { sameTargets=NO;break; }
    }
    if (s && !sameTargets) { ks999_detailRestoreBar(c);s=nil; }
    if (!s) {
        s=[KS999DetailBarState new];s.component=c;s.page=page;s.context=page.factoryContext;
        s.window=page.viewIfLoaded.window;s.background=bg;s.input=input;s.fake=fake;
        NSMutableArray *properties=[NSMutableArray array];
        for (UIView *v in targets) {
            KS999DetailBarProperty *p=[KS999DetailBarProperty new];p.view=v;p.parent=v.superview;
            p.outerBackground=(v==bg);p.nativeColor=v.backgroundColor;p.nativeHidden=v.hidden;[properties addObject:p];
        }
        s.properties=properties;
        objc_setAssociatedObject(c,&ks999_detailBarKey,s,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(input,&ks999_detailInputOwnerKey,s,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!ks999_detailBars) ks999_detailBars=[NSHashTable weakObjectsHashTable];
        [ks999_detailBars addObject:c];
    }
    [UIView performWithoutAnimation:^{
        for (KS999DetailBarProperty *p in s.properties) {
            UIView *v=p.view;if (!v || v.superview!=p.parent) continue;
            if (p.colorOwned && !ks999_detailEqualColor(v.backgroundColor,UIColor.clearColor)) p.colorYielded=YES;
            if (p.hiddenOwned && !v.hidden) p.hiddenYielded=YES;
            if (clear && !p.colorYielded) {
                if (!p.colorOwned) p.nativeColor=v.backgroundColor;
                p.colorOwned=YES;v.backgroundColor=UIColor.clearColor;
            } else if (p.colorOwned) {
                if (!p.colorYielded && ks999_detailEqualColor(v.backgroundColor,UIColor.clearColor)) v.backgroundColor=p.nativeColor;
                p.colorOwned=NO;
            }
            if (v==bg && hide && !p.hiddenYielded) {
                if (!p.hiddenOwned) p.nativeHidden=v.hidden;
                p.hiddenOwned=YES;v.hidden=YES;
            } else if (p.hiddenOwned) {
                if (!p.hiddenYielded && v.hidden) v.hidden=p.nativeHidden;
                p.hiddenOwned=NO;
            }
        }
    }];
    if (!clear && !hide) ks999_detailRestoreBar(c);
}

static void ks999_detailBarsForPage(KS999KwaiFollowBrowse *page) {
    id direct=page.containerFactory.bottomViewComponent;
    if (ks999_detailClass(direct,"KSGRMBottomViewComponent")) ks999_detailReconcileBar(direct);
    NSArray *components=page.componentManager.components;
    if (![components isKindOfClass:NSArray.class] || components.count>512) return;
    for (id c in components) {
        if (c!=direct && ks999_detailClass(c,"KSGRMBottomViewComponent") &&
            [(KS999KwaiDetailBottom *)c factoryContext]==page.factoryContext) ks999_detailReconcileBar(c);
    }
}
// 原生详情页在底栏位置另有一层半透明黑底（纯UIView，随卡片明暗计算0.35/0.4）。
// 只隐藏底栏自身时这层仍会把视频压暗；透明模式下按精确矩形与深色半透明身份清空，
// 原生换色只更新基线，离开页面/关闭透明/广告等不适用媒体时归还。
@interface KS999DetailShadeProperty : NSObject
@property (nonatomic, weak) UIView *view;
@property (nonatomic, strong) UIColor *nativeColor;
@property (nonatomic) BOOL owned;
@end
@implementation KS999DetailShadeProperty
@end
@interface KS999DetailGradientProperty : NSObject
@property (nonatomic, weak) UIView *view;
@property (nonatomic, weak) UIView *host;
@property (nonatomic, weak) UIWindow *window;
@property (nonatomic, weak) CAGradientLayer *layer;
@property (nonatomic, weak) KS999KwaiFollowDetail *detail;
@property (nonatomic, weak) KS999KwaiDetailGradient *component;
@property (nonatomic, weak) id model;
@property (nonatomic, weak) id feed;
@property (nonatomic, weak) KS999KwaiPhotoComponent *photo;
@property (nonatomic, weak) KS999KwaiSlideLayout *config;
@property (nonatomic, weak) UIViewController *page;
@property (nonatomic) CGRect nativeFrame;
@property (nonatomic) CGRect appliedFrame;
@property (nonatomic) BOOL owned;
@property (nonatomic) BOOL yielded;
@end
@implementation KS999DetailGradientProperty
@end
@interface KS999DetailShadeState : NSObject
@property (nonatomic, weak) KS999KwaiFollowDetail *detail;
@property (nonatomic, weak) UIView *host;
@property (nonatomic, copy) NSArray<KS999DetailShadeProperty *> *properties;
@property (nonatomic, copy) NSArray<KS999DetailGradientProperty *> *gradients;
@end
@implementation KS999DetailShadeState
@end
static char ks999_detailShadeKey;
static NSHashTable *ks999_detailShadeHosts;
static BOOL ks999_detailShadeReconciling;
static NSUInteger ks999_detailGradientNativeDepth;
static NSUInteger ks999_detailGradientRetiringDepth;

static BOOL ks999_detailDarkBackdrop(UIColor *color) {
    CGColorRef cg = color.CGColor;
    if (!cg) return NO;
    const CGFloat alpha = CGColorGetAlpha(cg);
    if (!(alpha > 0.01 && alpha < 0.999)) return NO;
    const CGFloat *parts = CGColorGetComponents(cg);
    if (!parts) return NO;
    const size_t count = CGColorGetNumberOfComponents(cg);
    if (count >= 4) return parts[0] < 0.3 && parts[1] < 0.3 && parts[2] < 0.3;
    if (count == 2) return parts[0] < 0.3;
    return NO;
}
static BOOL ks999_detailShadePage(KS999KwaiFollowDetail *detail, KS999KwaiFollowBrowse **pageOut) {
    if (!ks999_detailClass(detail,"KSTabBarNewSlideFeedViewController")) return NO;
    UIViewController *parent = detail.parentViewController;
    if (!ks999_detailClass(parent,"KSGRTabBarBrowseViewController")) return NO;
    if (pageOut) *pageOut = (id)parent;
    return YES;
}
static BOOL ks999_detailShadeExit(KS999KwaiFollowDetail *detail) {
    if (!ks999_isBottomBarTransparentEnabled()) return YES;
    KS999KwaiFollowBrowse *page = nil;
    if (!ks999_detailShadePage(detail,&page)) return YES;
    if (page.navigationController.topViewController != page || page.presentedViewController ||
        detail.presentedViewController) return YES;
    UIView *host = detail.viewIfLoaded, *root = page.viewIfLoaded;
    if (!host || !root || !host.window || host.window != root.window || host.superview == nil) return YES;
    KS999KwaiPhotoComponent *photo = detail.photoComponent;
    if (!photo) return YES;
    KS999KwaiVideoFeed *feed = photo.feed;
    if (!ks999_detailClass(feed,"KSFeed") || [feed kIsAd] || feed.isPanoramicVideo) return YES;
    if ([detail isInCommentVideoZoomingMode]) return YES;
    // 纯清屏仍退出；只有共用策略认可的清屏+进度条拖动继续清空底罩。
    if (detail.isInZoomInCleanScreenMode && !ks999_detailAllowsCleanScreenDrag(detail,nil,page)) return YES;
    return NO;
}
static BOOL ks999_detailShadeClearable(KS999KwaiFollowDetail *detail) {
    if (ks999_detailShadeExit(detail)) return NO;
    KS999KwaiPhotoComponent *photo = detail.photoComponent;
    return ks999_detailOrdinaryMedia(photo,photo.view) && ![photo useDuoContentLayout] &&
        ![photo useAdPhotoLayout] && ![photo useProfileStateLayout];
}
// 原生组件直接持有该渐变；只扩这层画布，不接管其 alpha/opacity/颜色或原生显示状态。
static KS999KwaiDetailGradient *ks999_detailGradientComponent(KS999KwaiFollowDetail *detail, UIView *host) {
    NSArray *components = detail.componentManager.components;
    if (![components isKindOfClass:NSArray.class] || components.count > 512) return nil;
    KS999KwaiDetailGradient *match = nil;
    for (id candidate in components) {
        if (!ks999_detailClass(candidate,"KSSlideGradientComponent") ||
            [(KS999KwaiDetailGradient *)candidate containerView] != host) continue;
        if (match) return nil;
        match = candidate;
    }
    return match;
}
// 只用于让“当前原生拥有者”重建几何，可跨新模型/窗口；绝不跨身份回放旧矩形。
static BOOL ks999_detailGradientPhysicalSame(KS999DetailGradientProperty *property) {
    UIView *view = property.view, *host = property.host;
    KS999KwaiFollowDetail *detail = property.detail;
    return view && host && detail.viewIfLoaded == host &&
        ks999_detailGradientComponent(detail,host) == property.component &&
        property.component.bottomGradientView == view && view.superview == host &&
        view.window == host.window;
}
static BOOL ks999_detailGradientSame(KS999DetailGradientProperty *property) {
    UIView *view = property.view, *host = property.host;
    KS999KwaiFollowDetail *detail = property.detail;
    return ks999_detailGradientPhysicalSame(property) && property.layer &&
        property.model && property.feed && property.photo && property.config && property.page &&
        detail.viewModel == property.model && detail.photoComponent == property.photo &&
        detail.photoComponent.feed == property.feed && detail.layoutConfig == property.config &&
        detail.parentViewController == property.page && view.layer == property.layer &&
        CGRectEqualToRect(host.bounds,property.appliedFrame) &&
        (!host.window || host.window == property.window);
}
static void ks999_detailSetGradientFrame(UIView *view, CGRect frame) {
    if (!view || CGRectEqualToRect(view.frame,frame)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    @try { view.frame = frame; }
    @finally { [CATransaction commit]; }
}
static void ks999_detailRestoreGradient(KS999DetailGradientProperty *property) {
    if (property.owned && !property.yielded && property.view &&
        CGRectEqualToRect(property.view.frame,property.appliedFrame)) {
        if (ks999_detailGradientSame(property)) {
            ks999_detailSetGradientFrame(property.view,property.nativeFrame);
        } else if (ks999_detailGradientPhysicalSame(property)) {
            // 同一视图已换身份：旧矩形不可回放，交给新身份的真实原生拥有者重建。
            ks999_detailGradientRetiringDepth++;
            @try { [property.component _updateGradientViewHeight]; }
            @finally { ks999_detailGradientRetiringDepth--; }
        }
    }
    property.owned = NO;
}
static BOOL ks999_detailGradientNativeRect(CGRect frame, CGRect canvas, CGFloat bottom) {
    return isfinite(frame.origin.y) && isfinite(frame.size.height) && frame.origin.y >= 0.0 &&
        frame.size.height >= 8.0 && frame.size.height <= canvas.size.height &&
        ks999_detailCanvasNear(frame.origin.x,canvas.origin.x) &&
        ks999_detailCanvasNear(frame.size.width,canvas.size.width) &&
        (ks999_detailCanvasNear(CGRectGetMaxY(frame),CGRectGetMaxY(canvas) - bottom) ||
         CGRectEqualToRect(frame,canvas));
}
static KS999DetailGradientProperty *ks999_detailUpdateGradient(UIView *host, CGFloat bottom,
        KS999DetailShadeState *state, KS999KwaiDetailGradient *nativeComponent) {
    KS999KwaiFollowDetail *detail = state.detail;
    KS999KwaiDetailGradient *component = ks999_detailGradientComponent(detail,host);
    UIView *view = component.bottomGradientView;
    KS999DetailGradientProperty *property = state.gradients.firstObject;
    if (property && !ks999_detailGradientSame(property)) {
        ks999_detailRestoreGradient(property);
        property = nil;
    }
    CGRect canvas = host.bounds;
    UIView *media = detail.photoComponent.view;
    if (!component || (nativeComponent && nativeComponent != component) ||
        !detail.viewModel || !detail.layoutConfig || !detail.photoComponent.feed || !detail.parentViewController ||
        !host.window || !view || view.superview != host || view.window != host.window ||
        !ks999_detailClass(view,"KSGradientView") || ![view.layer isKindOfClass:CAGradientLayer.class] ||
        !CGAffineTransformIsIdentity(view.transform) || !CGAffineTransformIsIdentity(host.transform) ||
        !media || media.superview != host || media.window != host.window ||
        !CGAffineTransformIsIdentity(media.transform) || !ks999_detailRect(media.frame,canvas) ||
        !ks999_detailCanvasNear(canvas.origin.x,0.0) || !ks999_detailCanvasNear(canvas.origin.y,0.0) ||
        !isfinite(canvas.size.width) || !isfinite(canvas.size.height) ||
        canvas.size.width <= 2.0 || canvas.size.height <= canvas.size.width) {
        if (property) ks999_detailRestoreGradient(property);
        return nil;
    }
    CGRect frame = view.frame;
    if (!property) {
        if (CGRectEqualToRect(frame,canvas) || !ks999_detailGradientNativeRect(frame,canvas,bottom)) return nil;
        property = [KS999DetailGradientProperty new];
        property.view = view; property.host = host; property.detail = detail; property.component = component;
        property.model = detail.viewModel; property.feed = detail.photoComponent.feed;
        property.photo = detail.photoComponent; property.config = detail.layoutConfig;
        property.page = detail.parentViewController;
        property.window = host.window; property.layer = (id)view.layer; property.nativeFrame = frame;
    } else if (nativeComponent) {
        // 已证高度事务完成后捕获真实新基线；它不同于未知写入，不能永久让权。
        if (!CGRectEqualToRect(frame,property.appliedFrame)) {
            if (!ks999_detailGradientNativeRect(frame,canvas,bottom)) {
                property.owned = NO; property.yielded = YES; return property;
            }
            property.nativeFrame = frame;
        }
        property.yielded = NO;
    } else if (property.owned && !CGRectEqualToRect(frame,property.appliedFrame)) {
        property.owned = NO; property.yielded = YES;
    }
    if (property.yielded) return property;
    property.appliedFrame = canvas; property.owned = YES;
    ks999_detailSetGradientFrame(view,canvas);
    return property;
}
static void ks999_detailRestoreShade(UIView *host) {
    KS999DetailShadeState *state = host ? objc_getAssociatedObject(host,&ks999_detailShadeKey) : nil;
    if (!state) return;
    for (KS999DetailShadeProperty *property in state.properties)
        if (property.view && property.owned && [property.view.backgroundColor isEqual:UIColor.clearColor])
            property.view.backgroundColor = property.nativeColor;
    for (KS999DetailGradientProperty *property in state.gradients) ks999_detailRestoreGradient(property);
    objc_setAssociatedObject(host,&ks999_detailShadeKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [ks999_detailShadeHosts removeObject:host];
}
static KS999DetailShadeProperty *ks999_detailUpdateBackdrop(UIView *view, CGRect rect,
        KS999DetailShadeState *state) {
    KS999DetailShadeProperty *property = nil;
    for (KS999DetailShadeProperty *candidate in state.properties)
        if (candidate.view == view) { property = candidate; break; }
    if (!ks999_detailRect(view.frame,rect)) {
        if (property && property.owned && [view.backgroundColor isEqual:UIColor.clearColor])
            view.backgroundColor = property.nativeColor;
        return nil;
    }
    if (!property && !ks999_detailDarkBackdrop(view.backgroundColor)) return nil;
    if (!property) {
        property = [KS999DetailShadeProperty new];
        property.view = view;
        property.nativeColor = view.backgroundColor ?: UIColor.clearColor;
    } else if (property.owned && view.backgroundColor && ![view.backgroundColor isEqual:UIColor.clearColor] &&
               ![view.backgroundColor isEqual:property.nativeColor]) {
        // 原生按新卡片重新计算固定色时记录新基线，继续清空。
        property.nativeColor = view.backgroundColor;
    }
    property.owned = YES;
    if (![view.backgroundColor isEqual:UIColor.clearColor]) view.backgroundColor = UIColor.clearColor;
    return property;
}
static void ks999_detailClearShade(KS999KwaiFollowDetail *detail, KS999KwaiDetailGradient *nativeComponent) {
    UIView *host = detail.viewIfLoaded;
    KS999KwaiFollowBrowse *page = nil;
    if (!host || !ks999_detailShadePage(detail,&page)) return;
    const CGFloat bottom = page.layoutConfig.bottomTabBarHeight;
    const CGSize size = host.bounds.size;
    if (!isfinite(bottom) || bottom < 8.0 || bottom > size.height / 3.0) {
        ks999_detailRestoreShade(host); return;
    }
    const CGRect rect = CGRectMake(0,size.height - bottom,size.width,bottom);
    KS999DetailShadeState *state = objc_getAssociatedObject(host,&ks999_detailShadeKey);
    if (!state) state = [KS999DetailShadeState new];
    state.detail = detail; state.host = host;
    NSMutableArray *properties = [NSMutableArray array];
    // 保留原83pt底罩算法；渐变改由原生组件唯一拥有者解析，不再按颜色猜选。
    for (UIView *view in host.subviews) {
        KS999DetailShadeProperty *backdrop = ks999_detailUpdateBackdrop(view,rect,state);
        if (backdrop) [properties addObject:backdrop];
    }
    KS999DetailGradientProperty *gradient = ks999_detailUpdateGradient(host,bottom,state,nativeComponent);
    NSArray *gradients = gradient ? @[gradient] : @[];
    for (KS999DetailGradientProperty *previous in state.gradients)
        if (previous != gradient) ks999_detailRestoreGradient(previous);
    state.properties = properties; state.gradients = gradients;
    objc_setAssociatedObject(host,&ks999_detailShadeKey,state,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!ks999_detailShadeHosts) ks999_detailShadeHosts = [NSHashTable weakObjectsHashTable];
    [ks999_detailShadeHosts addObject:host];
}
static void ks999_detailReconcileShade(UIViewController *value, KS999KwaiDetailGradient *nativeComponent) {
    if (!NSThread.isMainThread || ks999_detailShadeReconciling || ks999_detailGradientRetiringDepth ||
        (ks999_detailGradientNativeDepth && !nativeComponent) ||
        !ks999_detailClass(value,"KSTabBarNewSlideFeedViewController")) return;
    KS999KwaiFollowDetail *detail = (id)value;
    ks999_detailShadeReconciling = YES;
    @try {
        if (ks999_detailShadeClearable(detail)) ks999_detailClearShade(detail,nativeComponent);
        else ks999_detailRestoreShade(detail.viewIfLoaded);
    } @finally { ks999_detailShadeReconciling = NO; }
}
void ks999_reconcileDetailShade(UIViewController *value) {
    ks999_detailReconcileShade(value,nil);
}
void ks999_runDetailGradientLayout(id value, dispatch_block_t nativeLayout) {
    if (!nativeLayout) return;
    if (!NSThread.isMainThread || ks999_detailGradientRetiringDepth ||
        !ks999_detailClass(value,"KSSlideGradientComponent")) {
        nativeLayout(); return;
    }
    ks999_detailGradientNativeDepth++;
    @try {
        nativeLayout();
        KS999KwaiDetailGradient *component = value;
        UIView *host = component.containerView;
        UIResponder *owner = host.nextResponder;
        if (ks999_detailClass(owner,"KSTabBarNewSlideFeedViewController") &&
            [(KS999KwaiFollowDetail *)owner viewIfLoaded] == host)
            ks999_detailReconcileShade((id)owner,component);
    } @finally { ks999_detailGradientNativeDepth--; }
}
void ks999_restoreDetailShades(void) {
    if (!NSThread.isMainThread || ks999_detailShadeReconciling) return;
    for (UIView *host in ks999_detailShadeHosts.allObjects) ks999_detailRestoreShade(host);
}

void ks999_updateDetailBottom(id component,BOOL nativeColors,dispatch_block_t nativeUpdate) {
    if (!NSThread.isMainThread) { if (nativeUpdate) nativeUpdate();return; }
    if (ks999_detailBarNativeDepth) { if (nativeUpdate) nativeUpdate();return; }
    KS999DetailBarState *s=objc_getAssociatedObject(component,&ks999_detailBarKey);
    s.updating=YES;
    ks999_detailBarNativeDepth++;
    @try {
        if (nativeColors) ks999_detailRestoreProperties(s);
        else if (nativeUpdate) ks999_detailPrepareNativeHidden(s);
        if (nativeUpdate) nativeUpdate();
        // 明确赋色事务采用新基线；普通布局不能清掉让权记录。
        if (nativeColors) ks999_detailRestoreBar(component);
        if (ks999_detailClass(component,"KSGRMBottomViewComponent")) ks999_detailReconcileBar(component);
    } @finally { ks999_detailBarNativeDepth--;s.updating=NO; }
}
void ks999_updateDetailInput(UIView *view,BOOL nativeColors,dispatch_block_t nativeUpdate) {
    if (!NSThread.isMainThread) { if (nativeUpdate) nativeUpdate();return; }
    if (ks999_detailBarNativeDepth) { if (nativeUpdate) nativeUpdate();return; }
    UIView *input=ks999_detailClass(view,"KSTabCommentFakeInputView")?view.superview:view;
    KS999KwaiDetailBottom *component=ks999_detailClass(input,"KSCommentFakeInputViewContainer")?
        ks999_detailBottomForInput(input):nil;
    KS999DetailBarState *s=component?objc_getAssociatedObject(component,&ks999_detailBarKey):nil;
    if (s.updating) { if (nativeUpdate) nativeUpdate();return; }
    s.updating=YES;
    ks999_detailBarNativeDepth++;
    @try {
        if (nativeColors) ks999_detailRestoreProperties(s);
        else if (nativeUpdate) ks999_detailPrepareNativeHidden(s);
        if (nativeUpdate) nativeUpdate();
        if (nativeColors) ks999_detailRestoreBar(component);
        if (component) ks999_detailReconcileBar(component);
    } @finally { ks999_detailBarNativeDepth--;s.updating=NO; }
}
void ks999_updateFollowDetail(UIViewController *value) {
    if (!NSThread.isMainThread || ks999_detailScope || ks999_detailRestoring ||
        !ks999_detailClass(value,"KSTabBarNewSlideFeedViewController")) return;
    ks999_reconcileDetailShade(value);
    KS999KwaiPhotoComponent *photo=[(KS999KwaiFollowDetail *)value photoComponent];
    KS999DetailBinding *b=ks999_detailBinding(photo);
    BOOL enabled=ks999_isBottomBarTransparentEnabled();
    if (!enabled)
        objc_setAssociatedObject(photo,&ks999_detailRejectedKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!b) {
        KS999DetailMediaState *old=objc_getAssociatedObject(photo,&ks999_detailMediaKey);
        KS999DetailLayoutAction action=KS999DetailLayoutNative;
        ks999_detailResolveLayoutBinding(photo,nil,old,enabled,&action);
        if (action==KS999DetailLayoutRetained) return;
        ks999_detailRestoreMedia(photo);return;
    }
    if (!enabled) {
        ks999_detailRestoreMedia(photo);
    } else if ([photo useSimplifyAdapt] &&
             !ks999_detailSame(objc_getAssociatedObject(photo,&ks999_detailRejectedKey)) &&
             ks999_detailSize(photo.photoLayoutInfo.viewportContainerSize,
                 CGSizeMake(b.fullSize.width,b.fullSize.height-b.bottom))) {
        [UIView performWithoutAnimation:^{ [photo resetComponentFrame]; }];
    }
    ks999_detailBarsForPage(b.page);
}
void ks999_updateFollowBrowse(UIViewController *value) {
    if (!NSThread.isMainThread || ks999_detailScope || ks999_detailRestoring ||
        !ks999_detailClass(value,"KSGRTabBarBrowseViewController")) return;
    KS999KwaiFollowBrowse *page=(id)value;
    if (!ks999_detailPageContext(page)) { ks999_restoreFollowBrowse(page);return; }
    ks999_detailTrackPage(page);
    if (ks999_detailPageReady(page)) {
        KS999KwaiFollowDetail *detail=ks999_detailCurrentDetail(page);
        if (detail) ks999_updateFollowDetail(detail);
        else for (KS999KwaiPhotoComponent *photo in ks999_detailPhotos.allObjects) {
            KS999DetailMediaState *s=objc_getAssociatedObject(photo,&ks999_detailMediaKey);
            if (s.binding.page==page) ks999_updateFollowDetail(s.binding.detail);
        }
    } else {
        for (KS999KwaiPhotoComponent *photo in ks999_detailPhotos.allObjects) {
            KS999DetailMediaState *s=objc_getAssociatedObject(photo,&ks999_detailMediaKey);
            if (s.binding.page==page) ks999_detailRestoreMedia(photo);
        }
    }
    // 底栏属于页面上下文，不等待当前媒体是否支持画布扩展。
    ks999_detailBarsForPage(page);
}
void ks999_restoreFollowBrowse(UIViewController *page) {
    if (!NSThread.isMainThread || ks999_detailScope || ks999_detailRestoring) return;
    for (KS999KwaiPhotoComponent *photo in ks999_detailPhotos.allObjects) {
        KS999DetailMediaState *s=objc_getAssociatedObject(photo,&ks999_detailMediaKey);
        if (s.binding.page==page) ks999_detailRestoreMedia(photo);
    }
    for (KS999KwaiDetailBottom *c in ks999_detailBars.allObjects) {
        KS999DetailBarState *s=objc_getAssociatedObject(c,&ks999_detailBarKey);
        if (s.page==page) ks999_detailRestoreBar(c);
    }
    for (UIView *host in ks999_detailShadeHosts.allObjects) {
        KS999DetailShadeState *s=objc_getAssociatedObject(host,&ks999_detailShadeKey);
        if (s.detail.parentViewController==page) ks999_detailRestoreShade(host);
    }
}
void ks999_refreshFollowDetails(void) {
    if (!NSThread.isMainThread || ks999_detailScope || ks999_detailRestoring) return;
    for (KS999KwaiFollowBrowse *page in ks999_detailPages.allObjects) ks999_updateFollowBrowse(page);
    if (!ks999_isBottomBarTransparentEnabled()) {
        ks999_restoreDetailShades();
        for (KS999KwaiPhotoComponent *photo in ks999_detailPhotos.allObjects) ks999_detailRestoreMedia(photo);
    }
    if (!ks999_isBottomBarTransparentEnabled() && !ks999_isCommentInputHiddenEnabled())
        for (KS999KwaiDetailBottom *c in ks999_detailBars.allObjects) ks999_detailRestoreBar(c);
}
