#import "KS999BottomTabs.h"
#import "KS999SettingsController.h"
#import "KS999BottomTabLayout.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <string.h>

NSNotificationName const KS999BottomTabCatalogDidChangeNotification = @"com.ygxmm.ks999.bottom_tab_catalog_changed";
static NSString *const TabHiddenKey = @"com.ygxmm.ks999.hidden_bottom_tab_ids";

// 只记住由正式底栏回调确认过的根。设置页压栈后根视图可能已经离窗，不能依赖 keyWindow 查找。
static __weak KS999KwaiCubeRoot *TabRoot;
static __weak UIWindow *TabWindow;
static NSArray<NSDictionary<NSString *, id> *> *TabDirectory;
static NSSet<NSString *> *TabChoices;
static BOOL TabQueued, TabWriting;

static id TabObject(id object, NSString *name) {
    if (!object) return nil;
    SEL selector = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    const char *encoding = method ? method_getTypeEncoding(method) : NULL;
    if (!encoding || strcmp(encoding, "@16@0:8")) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

static NSString *TabString(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 128) return nil;
    NSString *text = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return text.length ? [text copy] : nil;
}

// 只用同一按钮上的业务标识，不根据显示文案、角标、选中位置或底栏的第几个槽位持久化。
// 快手 10137 的发布按钮没有标题，也没有 tabBarIdentifier，但有专属的控件类型。
static NSDictionary *TabRow(UIControl *item, id hulk) {
    NSString *key = nil, *title = nil;
    BOOL navigation = NO;
    if ([item isKindOfClass:objc_lookUpClass("KSCubePostTabBarItem")]) {
        key = @"action:post";
        title = @"发布（＋）";
    } else if ([item isKindOfClass:objc_lookUpClass("KSCubeShootSlotTabBarItem")]) {
        key = @"action:shoot";
        title = TabString(TabObject(item, @"title")) ?: @"拍摄入口";
    } else if ([item isKindOfClass:objc_lookUpClass("KSCubeVoiceTabBarItem")]) {
        key = @"action:voice";
        title = TabString(TabObject(item, @"title")) ?: @"语音入口";
    } else {
        NSString *token = TabString(TabObject(item, @"tabBarIdentifier"));
        if (!token) return nil;
        title = TabString(TabObject(item, @"title"));
        if (!title) title = TabString(item.accessibilityLabel);
        if (!title) return nil;
        navigation = item != hulk && object_getClass(item) == objc_lookUpClass("KSCubeBaseTabBarItem");
        key = [(navigation ? @"tab:" : @"other:") stringByAppendingString:token];
        // 不把原生已隐藏的项当成还能切换的入口；仍保留同一个业务标识方便恢复。
        if (navigation && !ks999_bottomTabIsNativeVisible((id)item.superview, item)) navigation = NO;
    }
    return @{@"id":key, @"title":title, @"navigation":@(navigation)};
}

// 完整目录始终来自原生 items（包括隐藏项）；不修改数组、配置、选中索引或分页控制器。
static NSArray *TabRead(KS999KwaiCubeBottomBar *bar, NSArray<UIControl *> **buttons) {
    *buttons = nil;
    if (!bar) return @[];
    @try {
        NSArray *items = TabObject(bar, @"items");
        if (![items isKindOfClass:NSArray.class] || !items.count || items.count > 8) return @[];
        items = [items copy];
        // 10137：原生根配置与按钮一一对应。换页装配时如只收到半份目录，先交还原生。
        id box = TabObject(bar, @"cubeBoxConfig");
        NSArray *children = TabObject(box, @"childrenConfig");
        if (![box isKindOfClass:objc_lookUpClass("KSCubeBoxPageConfig")] ||
            box != TabObject(bar.rootVC, @"cubePageConfig") || ![children isKindOfClass:NSArray.class] ||
            children.count != items.count) return @[];
        children = [children copy];
        Class base = objc_lookUpClass("KSCubeBaseTabBarItem");
        id biz = TabObject(bar, @"tabBarBiz");
        if (TabObject(biz, @"cubeTabVC") != bar.rootVC) return @[];
        id hulk = TabObject(biz, @"hulkTabBarItem");
        NSMutableArray *rows = [NSMutableArray arrayWithCapacity:items.count];
        NSMutableSet *seen = [NSMutableSet setWithCapacity:items.count];
        BOOL navigable = NO;
        for (UIControl *item in items) {
            if (![item isKindOfClass:base] || ![item isKindOfClass:UIControl.class] ||
                item.superview != bar || item.window != bar.window) return @[];
            id child = children[rows.count];
            if (TabObject(child, @"parent") != box) return @[];
            id config = TabObject(child, @"barConfig");
            if ([item isKindOfClass:objc_lookUpClass("KSCubePostTabBarItem")]) {
                if (![config isKindOfClass:objc_lookUpClass("KSCubeBottomBarPostItemConfig")] ||
                    TabObject(biz, @"postTabBarItem") != item) return @[];
            } else if (object_getClass(item) == base && item != hulk) {
                NSString *expected = TabString(TabObject(config, @"tabBarIdentifier"));
                if (![expected isEqualToString:TabString(TabObject(item, @"tabBarIdentifier"))]) return @[];
            }
            NSDictionary *row = TabRow(item, hulk);
            if (!row || [seen containsObject:row[@"id"]]) return @[];
            [seen addObject:row[@"id"]];
            [rows addObject:row];
            if ([row[@"navigation"] boolValue]) navigable = YES;
        }
        NSArray *now = TabObject(bar, @"items");
        NSArray *pages = TabObject(box, @"childrenConfig");
        if (!navigable || ![now isKindOfClass:NSArray.class] || now.count != items.count ||
            box != TabObject(bar, @"cubeBoxConfig") || ![pages isKindOfClass:NSArray.class] ||
            pages.count != items.count) return @[];
        for (NSUInteger i = 0; i < items.count; ++i) {
            if (items[i] != now[i] || children[i] != pages[i] || [items[i] superview] != bar) return @[];
        }
        *buttons = items;
        return [rows copy];
    } @catch (__unused NSException *exception) {
        return @[];
    }
}

static KS999KwaiCubeBottomBar *TabCurrentBar(void) {
    KS999KwaiCubeRoot *root = TabRoot;
    UIWindow *window = TabWindow;
    if (!root || !window || root.isBeingDismissed || !root.viewIfLoaded) return nil;
    if (root.viewIfLoaded.window) {
        if (root.viewIfLoaded.window != window) return nil;
    } else {
        UINavigationController *nav = root.navigationController;
        if (!nav || nav.viewIfLoaded.window != window ||
            [nav.viewControllers indexOfObjectIdenticalTo:root] == NSNotFound) return nil;
    }
    KS999KwaiCubeBottomBar *bar = (id)root.boxBarView;
    if (![bar isKindOfClass:objc_lookUpClass("KSCubeRFBottomBarView")] || bar.rootVC != root ||
        ![bar isDescendantOfView:root.viewIfLoaded] || bar.window != root.viewIfLoaded.window) return nil;
    return bar;
}

static void TabPublish(NSArray *rows) {
    if ([TabDirectory isEqualToArray:rows]) return;
    BOOL first = !TabDirectory;
    TabDirectory = rows;
    if (first || TabQueued) return;
    TabQueued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        TabQueued = NO;
        [NSNotificationCenter.defaultCenter postNotificationName:KS999BottomTabCatalogDidChangeNotification object:nil];
    });
}

NSArray<NSDictionary<NSString *, id> *> *ks999_bottomTabCatalog(void) {
    if (!NSThread.isMainThread) return @[];
    KS999KwaiCubeBottomBar *bar = TabCurrentBar();
    NSArray<UIControl *> *buttons = nil;
    NSArray *rows = TabRead(bar, &buttons);
    TabPublish(bar == TabCurrentBar() ? rows : @[]);
    return TabDirectory;
}

// 缺键即全显示。旧功能暂时消失时保留其选择，坏数据不部分生效，允许“恢复全部”清除。
static NSSet *TabReadChoices(void) {
    id raw = nil;
    @try { raw = [NSUserDefaults.standardUserDefaults objectForKey:TabHiddenKey]; }
    @catch (__unused NSException *exception) { return nil; }
    if (!raw) return [NSSet set];
    if (![raw isKindOfClass:NSArray.class]) return nil;
    NSMutableSet *result = [NSMutableSet set];
    for (id token in raw) {
        if (![token isKindOfClass:NSString.class]) return nil;
        NSUInteger prefix = [token hasPrefix:@"tab:"] ? 4 : [token hasPrefix:@"action:"] ? 7 :
                            [token hasPrefix:@"other:"] ? 6 : 0;
        if (!prefix || [token length] <= prefix || [token length] > prefix + 128) return nil;
        [result addObject:token];
    }
    return [result copy];
}

NSSet<NSString *> *ks999_hiddenBottomTabIDs(void) {
    if (!NSThread.isMainThread) return [NSSet set];
    if (!TabChoices) TabChoices = TabReadChoices() ?: [NSSet set];
    return TabChoices;
}

static BOOL TabCommit(NSSet *after) {
    BOOL stored = YES;
    @try {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        if (after.count) [defaults setObject:[after.allObjects sortedArrayUsingSelector:@selector(compare:)] forKey:TabHiddenKey];
        else [defaults removeObjectForKey:TabHiddenKey];
    } @catch (__unused NSException *exception) {
        stored = NO;
    }
    NSSet *actual = TabReadChoices();
    TabChoices = actual ?: [NSSet set];
    // 仅请求原有布局入口，当前不在窗口的底栏在下次 didMoveToWindow 时读取新偏好。
    [TabCurrentBar() setNeedsLayout];
    return stored && [actual isEqualToSet:after];
}

BOOL ks999_setBottomTabHidden(NSString *identifier, BOOL hidden, NSArray<NSDictionary<NSString *, id> *> *expectedCatalog) {
    if (!NSThread.isMainThread || TabWriting || !identifier.length || !expectedCatalog.count) return NO;
    TabWriting = YES;
    @try {
        NSArray *rows = ks999_bottomTabCatalog();
        // TabPublish 在内容未变时保留同一份不可变快照，A→B→A 后不再接受旧 A 的开关。
        if (rows != expectedCatalog) return NO;
        NSSet *before = TabReadChoices();
        if (!before) return NO;
        NSMutableSet *after = [before mutableCopy];
        if (hidden) [after addObject:identifier]; else [after removeObject:identifier];
        BOOL found = NO, remaining = NO;
        for (NSDictionary *row in rows) {
            NSString *key = row[@"id"];
            if ([key isEqualToString:identifier]) found = YES;
            if ([row[@"navigation"] boolValue] && ![after containsObject:key]) remaining = YES;
        }
        if (!found || (hidden && !remaining)) return NO;
        if ([before isEqualToSet:after]) { TabChoices = before; return YES; }
        return TabCommit(after);
    } @finally { TabWriting = NO; }
}

BOOL ks999_resetHiddenBottomTabs(void) {
    if (!NSThread.isMainThread || TabWriting) return NO;
    TabWriting = YES;
    @try { return TabCommit([NSSet set]); }
    @finally { TabWriting = NO; }
}

// “我”被隐藏后，用户仍须能进入设置撤销。只在实际隐藏该项的当前底栏上加双指手势。
static char TabRecoveryKey;
static NSString *const TabProfileID = @"tab:profile";

@interface KS999TabRecovery : NSObject
@end
@implementation KS999TabRecovery
+ (void)openSettings:(UILongPressGestureRecognizer *)press {
    if (!NSThread.isMainThread || press.state != UIGestureRecognizerStateBegan ||
        press.numberOfTouches != 2 || ![ks999_hiddenBottomTabIDs() containsObject:TabProfileID]) return;
    KS999KwaiCubeBottomBar *bar = TabCurrentBar();
    if (!bar.window || bar.hidden || press.view != bar || objc_getAssociatedObject(bar, &TabRecoveryKey) != press) return;
    ks999_openSettings(bar.rootVC);
}
@end

static void TabManageRecovery(KS999KwaiCubeBottomBar *bar, BOOL needed) {
    UILongPressGestureRecognizer *press = objc_getAssociatedObject(bar, &TabRecoveryKey);
    if (needed && press.view == bar) return;
    if (press.view == bar) [bar removeGestureRecognizer:press];
    if (!needed && !press) return;
    press = nil;
    if (needed) {
        press = [[UILongPressGestureRecognizer alloc] initWithTarget:KS999TabRecovery.class action:@selector(openSettings:)];
        press.numberOfTouchesRequired = 2;
        press.minimumPressDuration = .8;
        [bar addGestureRecognizer:press];
    }
    objc_setAssociatedObject(bar, &TabRecoveryKey, press, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void ks999_updateBottomTabs(KS999KwaiCubeBottomBar *bar, BOOL owned) {
    if (!NSThread.isMainThread || !bar) return;
    if (!owned) {
        TabManageRecovery(bar, NO);
        ks999_layoutBottomTabs(bar, @[], @[], nil);
        return;
    }
    TabRoot = bar.rootVC;
    TabWindow = bar.window;
    NSSet *hidden = ks999_hiddenBottomTabIDs();
    if (!hidden.count && !TabDirectory) return;
    NSArray<UIControl *> *items = nil;
    NSArray *rows = TabRead(bar, &items);
    if (bar != TabCurrentBar()) { items = nil; rows = @[]; }
    if (TabDirectory) TabPublish(rows);
    ks999_layoutBottomTabs(bar, items, rows, hidden);
    BOOL needsRecovery = NO;
    if ([hidden containsObject:TabProfileID]) {
        for (NSUInteger i = 0; i < rows.count; ++i) {
            if ([rows[i][@"id"] isEqualToString:TabProfileID] && items[i].alpha <= .01 &&
                ks999_bottomTabIsNativeVisible(bar, items[i])) { needsRecovery = YES; break; }
        }
    }
    TabManageRecovery(bar, needsRecovery);
}
