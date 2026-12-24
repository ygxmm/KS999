#import "KS999ShareSave.h"
#import "KS999ShareSavePolicy.h"
#import "KS999Config.h"
#import "KS999MediaPlan.h"
#import "KS999AlbumWriter.h"
#import "KS999SaveGlass.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <substrate.h>
#include <string.h>

// 分享器持有的作品会换绑；只给按钮弱绑定当前提供者，不把作品或 URL 挂在视图上。
@interface KS999ShareBinding : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, weak) id source;
@property(nonatomic, weak) UIView *button;
@property(nonatomic, weak) UILongPressGestureRecognizer *extraPress;
@property(nonatomic) BOOL picture;
@end
static char bindingKey;
static void bindButton(UIView *button, id source, BOOL picture);
static NSHashTable<KS999ShareBinding *> *pictureBindings;
static KS999AlbumWriter *activeWriter;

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
    if (!button.window || button.hidden || button.alpha <= 0.01 || !source ||
        objc_getAssociatedObject(button, &bindingKey) != link) return nil;
    id vm = readObject(source, "viewModel"), feed = readObject(vm, "feed");
    if (!isType(feed, "KSFeed") || isType(feed, "KSLiveFeed")) return nil;
    UIViewController *vc = nil;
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
    CGRect rect = [button convertRect:button.bounds toView:button.window];
    if (CGRectIsEmpty(rect) || !CGRectIntersectsRect(rect,button.window.bounds)) return nil;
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



// 同一次长按只有一个接收者。状态标记随识别器保留到本轮结束，不依赖联系人面板。
@interface KS999SavePress : NSObject
@property(nonatomic, weak) KS999ShareBinding *link;
@property(nonatomic, weak) id owner;
@property(nonatomic, weak) id feed;
@property(nonatomic, weak) UIViewController *controller;
@property(nonatomic, weak) UIWindow *window;
@property(nonatomic, copy) id identity;
@property(nonatomic, copy) NSArray<NSNumber *> *selections;
@property(nonatomic, copy) NSArray<NSNumber *> *kinds;
@property(nonatomic) NSUInteger count;
@property(nonatomic) long long page;
@property(nonatomic, strong) KS999GlassMenu *menu;
@end
@implementation KS999SavePress
@end

static char pressKey;
static __weak KS999SavePress *currentPress;
static __weak KS999GlassHUD *currentHUD;
static __weak KS999ShareBinding *hudLink;
static __weak id hudFeed;

// 圆环只属于开始保存的这一项。切换作品时撤回可点击区域，已启动的任务自行结算。
static void retireHUD(void) {
    [currentHUD dismissAnimated:NO];
    currentHUD = nil;
    hudLink = nil;
    hudFeed = nil;
}
static BOOL ownsHUD(KS999GlassHUD *hud) {
    if (!hud || currentHUD != hud) return NO;
    @try {
        KS999ShareBinding *link = hudLink;
        if (link && hudFeed && hud.window && link.button.window == hud.window &&
            boundFeed(link,NULL) == hudFeed) return YES;
    } @catch (__unused NSException *exception) {}
    retireHUD();
    return NO;
}

static void closePress(KS999SavePress *press, BOOL animated) {
    if (!press) return;
    if (currentPress == press) currentPress = nil;
    [press.menu dismissAnimated:animated];
    press.menu = nil;
    press.link = nil;
}

static void showFailure(UIView *anchor, NSString *text) {
    if (activeWriter || !anchor.window) return;
    retireHUD();
    hudLink = objc_getAssociatedObject(anchor,&bindingKey);
    currentHUD = [KS999GlassHUD showAtButton:anchor cancel:nil];
    [currentHUD finishText:text state:KS999GlassFailure];
}

static void beginSave(KS999ShareBinding *link, id feed, KS999MediaPlan *plan, NSInteger selection) {
    UIView *anchor = link.button;
    NSArray<KS999MediaItem *> *items = plan.items;
    if (selection >= 0) {
        if ((NSUInteger)selection >= items.count) return;
        items = @[items[(NSUInteger)selection]];
    }
    BOOL valid = NO;
    for (KS999MediaItem *item in items) if (item.available) { valid = YES; break; }
    if (!valid) { showFailure(anchor, @"当前没有可保存的文件"); return; }
    retireHUD();
    KS999AlbumWriter *writer = [KS999AlbumWriter new];
    __weak KS999AlbumWriter *job = writer;
    __block BOOL cancelling = NO;
    KS999GlassHUD *hud = [KS999GlassHUD showAtButton:anchor cancel:^{
        if (!job || activeWriter != job || !ownsHUD(currentHUD)) return;
        cancelling = YES;
        [job cancel];
    }];
    if (!hud) return;
    currentHUD = hud;
    hudLink = link;
    hudFeed = feed;
    activeWriter = writer;
    __weak KS999GlassHUD *progressHUD = hud;
    [writer startWithItems:items progress:^(NSUInteger done, NSUInteger total) {
        if (!job || activeWriter != job) return;
        if (!cancelling && ownsHUD(progressHUD)) [progressHUD updateDone:done total:total];
    } completion:^(NSUInteger saved, NSUInteger total, NSString *message) {
        if (!job || activeWriter != job) return;
        activeWriter = nil;
        if (!ownsHUD(progressHUD)) return;
        // 已提交的相册事务可能在点取消之后才成功，以最终回执计数。
        if (total && saved == total) {
            NSString *text = total == 1 ? @"已存入相册" :
                [NSString stringWithFormat:@"已保存 %lu 项", (unsigned long)saved];
            [progressHUD finishText:text state:KS999GlassSuccess];
        } else if (cancelling) {
            [progressHUD finishText:saved ? message : @"已取消" state:KS999GlassCancelled];
        } else {
            [progressHUD finishText:message state:KS999GlassFailure];
        }
    }];
}

static KS999SavePress *openPress(KS999ShareBinding *link) {
    UIViewController *vc = nil;
    id feed = boundFeed(link,&vc);
    if (!feed || !ks999_isShareSaveEnabled()) return nil;
    closePress(currentPress, NO);
    KS999SavePress *press = [KS999SavePress new];
    press.link = link;
    press.owner = link.source;
    press.controller = vc;
    press.window = link.button.window;
    press.feed = feed;
    id identity = readObject(feed,"photoId");
    if ([identity isKindOfClass:NSString.class] || [identity isKindOfClass:NSNumber.class]) press.identity = identity;
    if (activeWriter) {
        // 原任务离页后不在另一作品上放取消按钮；主动长按时提示任务仍在进行。
        if (!ownsHUD(currentHUD)) {
            KS999GlassHUD *busy = [KS999GlassHUD showAtButton:link.button cancel:nil];
            [busy finishText:@"上一项仍在保存" state:KS999GlassFailure];
        }
        return press;
    }
    retireHUD();
    KS999MediaPlan *plan = [KS999MediaPlan planForFeed:feed];
    NSUInteger count = plan.items.count;
    long long index = pageIndex(vc,count);
    NSMutableArray *titles = [NSMutableArray array], *details = [NSMutableArray array];
    NSMutableArray *indices = [NSMutableArray array], *symbols = [NSMutableArray array];
    void (^row)(NSString *, NSString *, NSString *, long long) = ^(NSString *title, NSString *symbol, NSString *detail, long long selection) {
        [titles addObject:title]; [symbols addObject:symbol];
        [details addObject:detail]; [indices addObject:@(selection)];
    };
    if (index >= 0 && plan.items[(NSUInteger)index].available) {
        BOOL live = plan.items[(NSUInteger)index].kind == KS999MediaLivePhoto;
        NSString *title = count > 1 ? [NSString stringWithFormat:@"保存第 %lld 张",index+1] :
            [NSString stringWithFormat:@"保存%@",plan.title];
        row(title,live ? @"livephoto" : @"arrow.down.to.line",live && count > 1 ? @"实况" : @"",index);
    }
    if (count > 1) {
        for (KS999MediaItem *item in plan.items) if (item.available) {
            row(@"保存全部",@"square.stack",[NSString stringWithFormat:@"%lu 张",(unsigned long)count],-1);
            break;
        }
    }
    if (!titles.count) {
        showFailure(link.button, @"未找到可保存的原文件");
        return press;
    }
    row(@"取消",@"xmark",@"",-2);
    press.selections = indices;
    NSMutableArray *kinds = [NSMutableArray arrayWithCapacity:count];
    for (KS999MediaItem *item in plan.items) [kinds addObject:@(item.kind)];
    press.kinds = kinds;
    press.count = count;
    press.page = index;
    press.menu = [KS999GlassMenu showAtButton:link.button titles:titles symbols:symbols details:details];
    if (!press.menu) return nil;
    currentPress = press;
    return press;
}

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
static void trackPress(KS999SavePress *press, UILongPressGestureRecognizer *gesture) {
    if (press != currentPress || !press.menu) return;
    KS999ShareBinding *link = press.link;
    UIView *button = link.button;
    UIWindow *window = press.window;
    BOOL ended = gesture.state == UIGestureRecognizerStateEnded;
    if ((!ended && gesture.state != UIGestureRecognizerStateChanged) || !window || button.window != window ||
        gesture.view != button || press.menu.window != window || !press.owner || link.source != press.owner ||
        !ks999_isShareSaveEnabled() || UIApplication.sharedApplication.applicationState != UIApplicationStateActive) {
        closePress(press,NO);
        return;
    }
    UIViewController *vc = nil;
    id feed = boundFeed(link,&vc);
    if (!feed || feed != press.feed || vc != press.controller ||
        (press.identity && ![press.identity isEqual:readObject(feed,"photoId")]) ||
        (press.page >= 0 && pageIndex(vc,press.count) != press.page)) {
        closePress(press,NO);
        return;
    }
    NSInteger row = [press.menu trackPoint:[gesture locationInView:window]];
    if (!ended) return;
    BOOL hit = row >= 0 && (NSUInteger)row < press.selections.count;
    long long selected = hit ? press.selections[(NSUInteger)row].longLongValue : -2;
    KSShareRoute route = ks999_shareRoute(YES, hit, YES, activeWriter != nil, selected, press.count);
    closePress(press,YES);
    if (route != KSShareSaveOne && route != KSShareSaveAll) return;
    KS999MediaPlan *plan = [KS999MediaPlan planForFeed:feed];
    if (!plan || plan.items.count != press.count ||
        (route == KSShareSaveOne && press.page != selected)) {
        showFailure(button,@"内容已变化，请重新长按"); return;
    }
    for (NSUInteger i = 0; i < plan.items.count; ++i) {
        if (route == KSShareSaveOne && i != (NSUInteger)selected) continue;
        if (plan.items[i].kind != press.kinds[i].unsignedIntegerValue) {
            showFailure(button,@"作品类型已变化，请重新长按"); return;
        }
    }
    beginSave(link,feed,plan,(NSInteger)selected);
}

// 只接管分享键上确认归属的这一轮长按。切卡、后台、关开关后仍吸收本轮尾事件，
// 防止松手落入没有收到 Began 的原生分享流程。未知按钮和普通单击始终留给快手。
static BOOL handlePress(UILongPressGestureRecognizer *gesture, KS999ShareBinding *pictureLink) {
    KS999SavePress *press = objc_getAssociatedObject(gesture,&pressKey);
    if (gesture.state == UIGestureRecognizerStateBegan) {
        if (press) {
            closePress(press,NO);
            objc_setAssociatedObject(gesture,&pressKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!ks999_isShareSaveEnabled()) return NO;
        @try {
            UIView *button = gesture.view;
            KS999ShareBinding *link = pictureLink;
            if (!link) {
                if (readObject(button,"longPressGestureRecognizer") != gesture) return NO;
                link = activeLink(button);
                if (link.picture) return NO;
            }
            if (!link || link.button != button) return NO;
            press = openPress(link);
            if (!press) return NO;
            objc_setAssociatedObject(gesture,&pressKey,press,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return YES;
        } @catch (__unused NSException *exception) { return NO; }
    }
    if (!press) return NO;
    @try { trackPress(press,gesture); }
    @catch (__unused NSException *exception) { closePress(press,NO); }
    if (gesture.state != UIGestureRecognizerStateChanged)
        objc_setAssociatedObject(gesture,&pressKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
}

static void (*nativePress)(id, SEL, id);
static void sharePressed(id tool, SEL cmd, id sender) {
    if (NSThread.isMainThread && [sender isKindOfClass:UILongPressGestureRecognizer.class] &&
        ((UILongPressGestureRecognizer *)sender).view == tool && handlePress(sender,nil)) return;
    nativePress(tool,cmd,sender);
}

static void (*nativeDisappear)(id, SEL, BOOL, unsigned long long);
static void shareDisappeared(id provider, SEL cmd, BOOL animated, unsigned long long reason) {
    if (NSThread.isMainThread) {
        if (currentPress.owner == provider) closePress(currentPress,NO);
        if (hudLink.source == provider) retireHUD();
    }
    nativeDisappear(provider,cmd,animated,reason);
}

@implementation KS999ShareBinding
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if (!self.picture || !ks999_isShareSaveEnabled() || gesture != self.extraPress || gesture.view != self.button) return NO;
    @try { return boundFeed(self,NULL) != nil; }
    @catch (__unused NSException *exception) { return NO; }
}
- (void)pressed:(UILongPressGestureRecognizer *)gesture {
    if (gesture == self.extraPress) handlePress(gesture,self);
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
    if (!button || !source) return;
    KS999ShareBinding *link = objc_getAssociatedObject(button, &bindingKey);
    if (!link) {
        link = [KS999ShareBinding new];
        link.button = button;
        link.picture = picture;
        objc_setAssociatedObject(button, &bindingKey, link, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (picture) [pictureBindings addObject:link];
    }
    if (currentPress.link == link && (link.source != source ||
        readObject(readObject(source,"viewModel"),"feed") != currentPress.feed)) closePress(currentPress,NO);
    if (hudLink == link && (link.source != source ||
        (hudFeed && readObject(readObject(source,"viewModel"),"feed") != hudFeed))) retireHUD();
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
    if (!pictureBindings) {
        pictureBindings = [NSHashTable weakObjectsHashTable];
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:UIApplicationWillResignActiveNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                closePress(currentPress,NO);
            }];
        [center addObserverForName:KS999ShareSaveDidChangeNotification object:nil
            queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                if (!ks999_isShareSaveEnabled()) {
                    closePress(currentPress,NO);
                    retireHUD();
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
        SEL disappear = sel_registerName("componentDidDisappear:reason:");
        if (matchesABI(provider,disappear,"v28@0:8B16Q20"))
            MSHookMessageEx(provider,disappear,(IMP)shareDisappeared,(IMP *)&nativeDisappear);
        MSHookMessageEx(tool,press,(IMP)sharePressed,(IMP *)&nativePress);
        slide = YES;
    }
    Class bottom = objc_lookUpClass("KSNewImageFeedBottomOperateView");
    if (!picture && matchesABI(bottom,@selector(layoutSubviews),"v16@0:8") &&
        matchesABI(bottom,sel_registerName("shareButton"),"@16@0:8")) {
        MSHookMessageEx(bottom,@selector(layoutSubviews),(IMP)pictureLayout,(IMP *)&nativeLayout);
        picture = YES;
    }
}
