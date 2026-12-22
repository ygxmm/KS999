#import "KS999ShareSave.h"
#import "KS999ShareSavePolicy.h"
#import "KS999Config.h"
#import "KS999MediaPlan.h"
#import "KS999AlbumWriter.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <substrate.h>
#include <string.h>

// 分享器持有的作品会换绑；只给按钮弱绑定当前提供者，不把作品或 URL 挂在视图上。
@class KS999NativeSharePanel;
@interface KS999ShareBinding : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, weak) id source;
@property(nonatomic, weak) UIView *button;
@property(nonatomic, weak) UILongPressGestureRecognizer *extraPress;
@property(nonatomic) BOOL picture;
@property(nonatomic, weak) KS999NativeSharePanel *picturePanel;
@end
static char bindingKey;
static void bindButton(UIView *button, id source, BOOL picture);
static NSHashTable<KS999ShareBinding *> *pictureBindings;
static KS999AlbumWriter *activeWriter;
static __weak UILabel *statusLabel;

static BOOL matchesABI(Class cls, SEL cmd, const char *encoding) {
    Method m = cls ? class_getInstanceMethod(cls, cmd) : NULL;
    const char *actual = m ? method_getTypeEncoding(m) : NULL;
    return actual && !strcmp(actual, encoding);
}
static BOOL isType(id obj, const char *name) {
    Class cls = objc_lookUpClass(name);
    return cls && [obj isKindOfClass:cls];
}
static id readObject(id obj, const char *name) {
    SEL sel = sel_registerName(name);
    if (!obj || !matchesABI(object_getClass(obj), sel, "@16@0:8")) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(obj, sel);
}
static long long readIndex(id obj, const char *name) {
    SEL sel = sel_registerName(name);
    if (!obj || !matchesABI(object_getClass(obj), sel, "q16@0:8")) return -1;
    return ((long long (*)(id, SEL))objc_msgSend)(obj, sel);
}

// 10137 实测：KSSlideBindingGroup → KSSlideShareItemElement → itemView。
// 不按 itemType 数值猜身份；不从窗口找按钮，也不依赖特定首页标签。
static UIView *shareTool(id provider) {
    id group = readObject(provider, "modelListener");
    SEL lookup = sel_registerName("currentElementForProvider:");
    if (!isType(group, "KSSlideGroup") || !matchesABI(object_getClass(group), lookup, "@24@0:8@16")) return nil;
    id element = ((id (*)(id, SEL, id))objc_msgSend)(group, lookup, provider);
    if (!isType(element, "KSSlideShareItemElement")) return nil;
    id tool = readObject(element, "itemView");
    return isType(tool, "KSTabBarNewSlideFeedToolItemView") ? tool : nil;
}

static id boundFeed(KS999ShareBinding *link, UIViewController **outVC) {
    UIView *button = link.button;
    id source = link.source;
    if (!button.window || !source || objc_getAssociatedObject(button, &bindingKey) != link) return nil;
    id vm = readObject(source, "viewModel"), feed = readObject(vm, "feed");
    if (!isType(feed, "KSFeed") || isType(feed, "KSLiveFeed")) return nil;
    UIViewController *vc;
    if (link.picture) {
        vc = readObject(source, "operateViewDelegate");
        if (readObject(source, "shareButton") != button || !isType(vc, "KSNewImageFeedViewController") ||
            readObject(vc, "bottomOperateView") != source || readObject(vc, "viewModel") != vm) return nil;
    } else {
        if (shareTool(source) != button || readObject(source, "currentFeed") != feed) return nil;
        id ctx = readObject(source, "coreContext");
        vc = readObject(readObject(ctx, "commonContext"), "viewController");
    }
    if (![vc isKindOfClass:UIViewController.class] || vc.viewIfLoaded.window != button.window ||
        vc.isBeingDismissed || vc.isMovingFromParentViewController) return nil;
    if (outVC) *outVC = vc;
    return feed;
}

static long long pageIndex(UIViewController *vc, NSUInteger count) {
    if (count < 2) return ks999_shareIndex(-1, count);
    id photo = readObject(vc, "photoComponent");
    if (isType(vc, "KSTabBarNewSlideFeedViewController") && !isType(photo, "KSTabBarFeedGalleryComponent"))
        photo = readObject(vc, "galleryComponent");
    if (!isType(photo, "KSTabBarFeedGalleryComponent") && !isType(photo, "KSFeedGalleryComponent")) return -1;
    id pages = readObject(photo, "pagesView");
    if (![pages isKindOfClass:UIScrollView.class] || ((UIScrollView *)pages).window != vc.viewIfLoaded.window ||
        readIndex(pages, "numberOfPages") != (long long)count) return -1;
    return ks999_shareIndex(readIndex(pages, "currentPage"), count);
}

// 原生菜单是否提供“下载”不是播放资源是否可直接保存的依据。
// 不改快手权限；仅普通可见作品。拒绝私密、付费、受保护和服务端明确拒绝的资源。
static BOOL canSave(id feed) {
    if (!isType(feed,"KSFeed") || isType(feed,"KSLiveFeed")) return NO;
    const char *blocked[] = {"kIsPrivate", "privacy", "isKSerialPayFeed", "isKsTube_PaySerialFeed",
                             "kste_isPayTube", "kste_isTubePayFeed", "isAdPayEpisode"};
    for (NSUInteger i=0; i<sizeof(blocked)/sizeof(blocked[0]); ++i) {
        SEL flag = sel_registerName(blocked[i]);
        if (!matchesABI(object_getClass(feed),flag,"B16@0:8") || ((BOOL (*)(id,SEL))objc_msgSend)(feed,flag)) return NO;
    }
    if (!matchesABI(object_getClass(feed),sel_registerName("photoDownloadResponse"),"@16@0:8")) return NO;
    id response = readObject(feed, "photoDownloadResponse");
    if (!response) return YES;
    SEL denied = sel_registerName("photoDownloadDeny");
    return matchesABI(object_getClass(response), denied, "B16@0:8") &&
           !((BOOL (*)(id, SEL))objc_msgSend)(response, denied);
}

// 只有用户点了菜单项才请求相册权限。进度按钮属于发起的窗口，不借用分享面板。
static void showStatus(UIWindow *window, NSString *text, KS999AlbumWriter *writer) {
    if (!window) return;
    if (writer && statusLabel.window == window && statusLabel.userInteractionEnabled) {
        statusLabel.text = text;
        return;
    }
    [statusLabel removeFromSuperview];
    UILabel *bar = [UILabel new];
    statusLabel = bar;
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    bar.backgroundColor = [UIColor colorWithWhite:0.09 alpha:0.94];
    bar.layer.cornerRadius = 16;
    bar.clipsToBounds = YES;
    bar.numberOfLines = 3;
    bar.textAlignment = NSTextAlignmentCenter;
    bar.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    bar.text = text;
    bar.textColor = UIColor.whiteColor;
    [window addSubview:bar];
    UILayoutGuide *safe = window.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [bar.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [bar.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
        [bar.widthAnchor constraintEqualToAnchor:safe.widthAnchor multiplier:0.86],
        [bar.heightAnchor constraintEqualToConstant:writer ? 46 : 72]
    ]];
    if (writer) {
        bar.userInteractionEnabled = YES;
        bar.accessibilityTraits = UIAccessibilityTraitButton;
        [bar addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:writer action:@selector(cancel)]];
    } else {
        bar.userInteractionEnabled = NO;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            [bar removeFromSuperview];
        });
    }
}

static void beginSave(KS999ShareBinding *link, id feed, id identity, KS999MediaPlan *plan, NSInteger selection) {
    if (!ks999_isShareSaveEnabled() || activeWriter) return;
    UIWindow *window = link.button.window;
    @try {
        // 原生会复用同一按钮甚至提供者。操作必须仍属于长按时的原作品。
        if (!window || boundFeed(link, NULL) != feed ||
            (identity && ![identity isEqual:readObject(feed,"photoId")]) || !canSave(feed)) {
            showStatus(window, @"作品已切换或当前不允许保存", nil);
            return;
        }
    } @catch (__unused NSException *exception) { return; }
    NSArray *sources = plan.sources;
    NSIndexSet *videos = plan.videos;
    if (selection >= 0) {
        if ((NSUInteger)selection >= sources.count) return;
        sources = @[sources[(NSUInteger)selection]];
        videos = [videos containsIndex:(NSUInteger)selection] ? [NSIndexSet indexSetWithIndex:0] : [NSIndexSet indexSet];
    }
    activeWriter = [KS999AlbumWriter new];
    __weak KS999AlbumWriter *job = activeWriter;
    __weak UIWindow *host = window;
    [activeWriter startWithSources:sources videos:videos progress:^(NSUInteger done, NSUInteger total) {
        if (!job || activeWriter != job) return;
        NSString *text = [NSString stringWithFormat:@"正在保存  %lu / %lu    ·    点此取消", (unsigned long)done, (unsigned long)total];
        showStatus(host, text, job);
    } completion:^(__unused NSUInteger saved, __unused NSUInteger total, NSString *message) {
        if (!job || activeWriter != job) return;
        activeWriter = nil;
        [statusLabel removeFromSuperview];
        showStatus(host, message, nil);
    }];
}

// 快手自己的横条拥有位置、动画、触觉与滑选。每次展示新建动作模型，绝不改联系人模型。
@interface KS999NativeSharePanel : UIView
- (void)showPanelInWindowWith:(id)button andItemModels:(NSArray *)models;
- (void)receciveLongPressGesture:(UILongPressGestureRecognizer *)gesture;
- (void)hidePanelWith:(BOOL)animated;
@end
@interface KS999PanelChoice : NSObject
@property(nonatomic, weak) KS999ShareBinding *link;
@property(nonatomic, weak) id feed;
@property(nonatomic, copy) id identity;
@property(nonatomic, copy) NSArray *models;
@property(nonatomic, copy) NSArray<NSString *> *symbols;
@property(nonatomic, copy) NSArray<NSNumber *> *indices;
@property(nonatomic) NSUInteger count;
@property(nonatomic) BOOL fired;
@end
@implementation KS999PanelChoice
@end

static Class panelClass, modelClass;
static __weak KS999NativeSharePanel *currentPanel;
static KS999ShareBinding *pressSource;
static char choiceKey;
static void (*nativeShow)(id, SEL, id, id);
static void (*nativeCommit)(id, SEL, long long);

// 只在原生长按开始与同步 show 之间传递按钮身份；单击和其余手势状态始终由快手派发。
static void (*nativeAppear)(id, SEL, BOOL, unsigned long long);
static void shareAppeared(id provider, SEL cmd, BOOL animated, unsigned long long reason) {
    nativeAppear(provider, cmd, animated, reason);
    if (!NSThread.isMainThread) return;
    @try { bindButton(shareTool(provider), provider, NO); }
    @catch (__unused NSException *exception) {}
}

// 复用期间首次绑定可能早于元素建立。只用当前页已实测的单一分享代理，且必须反查到同一个按钮。
static KS999ShareBinding *activeLink(UIView *tool) {
    KS999ShareBinding *link = objc_getAssociatedObject(tool,&bindingKey);
    if (link && boundFeed(link,NULL)) return link;
    id content = readObject(tool.window.rootViewController,"contentViewController");
    id tab = readObject(readObject(content,"homeViewController"),"selectedVC");
    id vc = readObject(readObject(tab,"grootController"),"currentDetailViewController");
    id proxy = readObject(readObject(vc,"processorManager"),"shareItemProviderProcessor");
    NSHashTable *owners = readObject(proxy,"delegates");
    if (![owners isKindOfClass:NSHashTable.class] || owners.count != 1) return nil;
    id provider = owners.anyObject;
    if (!isType(provider,"KSTabbarShareItemProvider") || shareTool(provider) != tool) return nil;
    bindButton(tool,provider,NO);
    return objc_getAssociatedObject(tool,&bindingKey);
}
static void (*nativePress)(id, SEL, id);
static void sharePressed(id tool, SEL cmd, id sender) {
    if (!NSThread.isMainThread) { nativePress(tool,cmd,sender); return; }
    KS999ShareBinding *previous = pressSource;
    pressSource = nil;
    @try {
        if ([sender isKindOfClass:UILongPressGestureRecognizer.class] &&
            ((UILongPressGestureRecognizer *)sender).state == UIGestureRecognizerStateBegan &&
            ks999_isShareSaveEnabled() && readObject(tool,"longPressGestureRecognizer") == sender)
            pressSource = activeLink(tool);
    } @catch (__unused NSException *exception) { pressSource = nil; }
    @try { nativePress(tool,cmd,sender); }
    @finally { pressSource = previous; }
}

static KS999PanelChoice *choicesFor(KS999ShareBinding *link) {
    UIViewController *vc = nil;
    id feed = boundFeed(link,&vc);
    if (!feed || !ks999_isShareSaveEnabled()) return nil;
    BOOL allowed = canSave(feed);
    KS999MediaPlan *plan = allowed ? [KS999MediaPlan planForFeed:feed] : nil;
    NSUInteger count = plan.sources.count;
    long long index = pageIndex(vc,count);
    NSMutableArray *models = [NSMutableArray array];
    NSMutableArray *indices = [NSMutableArray array], *symbols = [NSMutableArray array];
    void (^row)(NSString *, NSString *, long long) = ^(NSString *title, NSString *symbol, long long selection) {
        id model = [modelClass new];
        if (!model) return;
        ((void (*)(id,SEL,id))objc_msgSend)(model,sel_registerName("setTitle:"),title);
        [models addObject:model]; [indices addObject:@(selection)]; [symbols addObject:symbol];
    };
    if (!activeWriter && index >= 0 && plan.sources[(NSUInteger)index].count) {
        NSString *title = count > 1 ? [NSString stringWithFormat:@"保存第%lld张",index+1] :
            ([plan.title isEqualToString:@"视频"] ? @"保存原画视频" : [NSString stringWithFormat:@"保存%@",plan.title]);
        row(title,@"arrow.down.circle.fill",index);
    }
    if (!activeWriter && count > 1) {
        for (NSArray *urls in plan.sources) if (urls.count) {
            row(@"保存全部",@"square.stack.3d.up.fill",-1);
            break;
        }
    }
    NSString *cancel = models.count ? @"取消" : (activeWriter ? @"正在保存" : (allowed ? @"没有可保存的资源" : @"该作品不允许下载"));
    row(cancel,@"xmark.circle.fill",-2);
    if (!models.count) return nil;
    KS999PanelChoice *choice = [KS999PanelChoice new];
    choice.link = link; choice.feed = feed;
    id identity = readObject(feed,"photoId");
    if ([identity isKindOfClass:NSString.class] || [identity isKindOfClass:NSNumber.class]) choice.identity = identity;
    choice.models = models; choice.indices = indices; choice.symbols = symbols; choice.count = count;
    return choice;
}

static void showNative(id owner, SEL cmd, id target, id original) {
    if (!NSThread.isMainThread) { nativeShow(owner,cmd,target,original); return; }
    KS999PanelChoice *choice = nil;
    @try {
        if (pressSource && ks999_isShareSaveEnabled()) {
            UIView *button = pressSource.button;
            if (target == button || (!pressSource.picture && readObject(button,"button") == target))
                choice = choicesFor(pressSource);
        }
    } @catch (__unused NSException *exception) { choice = nil; }
    objc_setAssociatedObject(owner,&choiceKey,choice,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (choice) currentPanel = owner;
    else if (owner == currentPanel) currentPanel = nil;
    nativeShow(owner,cmd,target,choice ? choice.models : original);
    if (!choice || objc_getAssociatedObject(owner,&choiceKey) != choice) return;
    @try {
        NSArray *views = readObject(owner,"itemViews"), *models = readObject(owner,"itemModels");
        if (![views isKindOfClass:NSArray.class] || ![models isKindOfClass:NSArray.class] ||
            views.count != choice.models.count || views.count != models.count) return;
        for (NSUInteger i = 0; i < views.count; ++i) {
            UIImageView *icon = views[i];
            if (models[i] != choice.models[i] || ![icon isKindOfClass:UIImageView.class]) continue;
            UIColor *color = choice.indices[i].longLongValue == -2 ? UIColor.systemGrayColor : UIColor.systemBlueColor;
            UIImage *glyph = [UIImage systemImageNamed:choice.symbols[i]];
            icon.image = [glyph imageWithTintColor:color renderingMode:UIImageRenderingModeAlwaysOriginal];
            icon.backgroundColor = UIColor.whiteColor;
            icon.accessibilityLabel = readObject(models[i],"title");
        }
    } @catch (__unused NSException *exception) { choice.fired = YES; [owner hidePanelWith:NO]; }
}

static void commitNative(id owner, SEL cmd, long long index) {
    KS999PanelChoice *choice = objc_getAssociatedObject(owner,&choiceKey);
    if (!choice) { nativeCommit(owner,cmd,index); return; }
    // 自有模型的旧回调不能按相同序号转发给真实联系人。
    if (!NSThread.isMainThread || choice.fired) return;
    choice.fired = YES;
    @try {
        NSArray *models = readObject(owner,"itemModels");
        BOOL bound = owner == currentPanel && index >= 0 && (unsigned long long)index < choice.models.count &&
            [models isKindOfClass:NSArray.class] && models.count == choice.models.count &&
            models[(NSUInteger)index] == choice.models[(NSUInteger)index];
        long long selected = bound ? choice.indices[(NSUInteger)index].longLongValue : -2;
        KS999ShareBinding *link = choice.link;
        id feed = choice.feed;
        KSShareRoute route = ks999_shareRoute(YES,bound && feed && link,ks999_isShareSaveEnabled(),activeWriter != nil,selected,choice.count);
        if (owner == currentPanel) currentPanel = nil;
        [owner hidePanelWith:NO];
        if (route == KSShareSaveOne || route == KSShareSaveAll) {
            if (boundFeed(link,NULL) != feed || !canSave(feed)) return;
            KS999MediaPlan *plan = [KS999MediaPlan planForFeed:feed];
            if (!plan || plan.sources.count != choice.count) return;
            beginSave(link,feed,choice.identity,plan,(NSInteger)selected);
        }
    } @catch (__unused NSException *exception) { return; }
}

// 图片详情页的分享控件没有原生长按回调，在这个按钮上使用同类原生面板，不改其单击。
@implementation KS999ShareBinding
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if (!self.picture || !ks999_isShareSaveEnabled() || gesture != self.extraPress || gesture.view != self.button) return NO;
    @try { return boundFeed(self,NULL) != nil; }
    @catch (__unused NSException *exception) { return NO; }
}
- (void)pressed:(UILongPressGestureRecognizer *)gesture {
    if (gesture != self.extraPress || !ks999_isShareSaveEnabled()) return;
    if (gesture.state == UIGestureRecognizerStateBegan) {
        KS999ShareBinding *previous = pressSource;
        @try {
            if (!boundFeed(self,NULL)) return;
            KS999NativeSharePanel *panel = [panelClass new];
            self.picturePanel = panel;
            pressSource = self;
            [panel showPanelInWindowWith:self.button andItemModels:@[]];
        } @finally { pressSource = previous; }
    } else if (self.picturePanel && self.picturePanel == currentPanel) {
        [self.picturePanel receciveLongPressGesture:gesture];
    }
}
@end

static void syncPictureButton(KS999ShareBinding *link) {
    UIView *button = link.button;
    if (!button || objc_getAssociatedObject(button, &bindingKey) != link) return;
    UILongPressGestureRecognizer *gr = link.extraPress;
    if (ks999_isShareSaveEnabled()) {
        if (!gr) {
            gr = [[UILongPressGestureRecognizer alloc] initWithTarget:link action:@selector(pressed:)];
            gr.cancelsTouchesInView = YES;
            gr.delegate = link;
            [button addGestureRecognizer:gr];
            link.extraPress = gr;
        }
    } else if (gr && gr.view == button) {
        [button removeGestureRecognizer:gr];
        link.extraPress = nil;
    }
}
static void bindButton(UIView *button, id source, BOOL picture) {
    if (!button) return;
    KS999ShareBinding *link = objc_getAssociatedObject(button, &bindingKey);
    if (!link) {
        link = [KS999ShareBinding new];
        link.button = button;
        link.picture = picture;
        objc_setAssociatedObject(button, &bindingKey, link, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (picture) [pictureBindings addObject:link];
    }
    link.source = source;
    if (picture) syncPictureButton(link);
}

// 独立图文页只在声明的分享 UIControl 上挂手势。原 clickShareButtonAction 不变。
static void (*nativeLayout)(id, SEL);
static void pictureLayout(id owner, SEL cmd) {
    nativeLayout(owner, cmd);
    if (!NSThread.isMainThread) return;
    @try {
        UIControl *button = readObject(owner, "shareButton");
        if ([button isKindOfClass:UIControl.class]) bindButton(button, owner, YES);
    } @catch (__unused NSException *exception) {}
}

void ks999_installShareSaveHooks(void) {
    static BOOL slide, picture;
    if (!NSThread.isMainThread || (slide && picture)) return;
    if (!panelClass) {
        Class cls = objc_lookUpClass("KSSlideShareItemLongPressPanel");
        Class model = objc_lookUpClass("KSShareItemLongPressItemModel");
        SEL show = sel_registerName("showPanelInWindowWith:andItemModels:");
        SEL commit = sel_registerName("handleDidClickItemAt:");
        if (!matchesABI(cls,show,"v32@0:8@16@24") || !matchesABI(cls,commit,"v24@0:8q16") ||
            !matchesABI(cls,sel_registerName("hidePanelWith:"),"v20@0:8B16") ||
            !matchesABI(cls,sel_registerName("itemModels"),"@16@0:8") ||
            !matchesABI(cls,sel_registerName("itemViews"),"@16@0:8") ||
            !matchesABI(model,sel_registerName("setTitle:"),"v24@0:8@16")) return;
        modelClass = model; panelClass = cls;
        MSHookMessageEx(cls,commit,(IMP)commitNative,(IMP *)&nativeCommit);
        MSHookMessageEx(cls,show,(IMP)showNative,(IMP *)&nativeShow);
        pictureBindings = [NSHashTable weakObjectsHashTable];
        [NSNotificationCenter.defaultCenter addObserverForName:KS999ShareSaveDidChangeNotification
            object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
                if (!ks999_isShareSaveEnabled()) {
                    KS999NativeSharePanel *panel = currentPanel;
                    KS999PanelChoice *choice = objc_getAssociatedObject(panel,&choiceKey);
                    if (choice) { choice.fired = YES; [panel hidePanelWith:NO]; }
                    currentPanel = nil;
                    [activeWriter cancel];
                }
                for (KS999ShareBinding *link in pictureBindings.allObjects) syncPictureButton(link);
            }];
    }
    Class provider = objc_lookUpClass("KSTabbarShareItemProvider");
    Class tool = objc_lookUpClass("KSTabBarNewSlideFeedToolItemView");
    SEL appear = sel_registerName("componentDidAppear:reason:"), press = sel_registerName("itemLongPressed:");
    if (!slide && matchesABI(provider,appear,"v28@0:8B16Q20") && matchesABI(tool,press,"v24@0:8@16")) {
        MSHookMessageEx(provider,appear,(IMP)shareAppeared,(IMP *)&nativeAppear);
        MSHookMessageEx(tool,press,(IMP)sharePressed,(IMP *)&nativePress);
        slide = YES;
    }
    Class bottom = objc_lookUpClass("KSNewImageFeedBottomOperateView");
    if (!picture && matchesABI(bottom,@selector(layoutSubviews),"v16@0:8") &&
        matchesABI(panelClass,sel_registerName("receciveLongPressGesture:"),"v24@0:8@16") &&
        matchesABI(bottom,sel_registerName("shareButton"),"@16@0:8")) {
        MSHookMessageEx(bottom,@selector(layoutSubviews),(IMP)pictureLayout,(IMP *)&nativeLayout);
        picture = YES;
    }
}
