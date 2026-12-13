#import "KS999HomeChannelPreferences.h"
#import "KS999HomeChannelRuntime.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>

NSString *const KS999HiddenHomeChannelIDsKey = @"com.ygxmm.ks999.hidden_home_channel_ids";
NSString *const KS999HomeChannelSortHiddenKey = @"com.ygxmm.ks999.hide_home_channel_sort";
NSNotificationName const KS999HomeChannelPreferencesDidChangeNotification = @"com.ygxmm.ks999.home_channel_preferences_changed";

// Directory getter chain observed read-only on 14.11.10 (10118), PID 9689;
// see ../readonly/directory-verification.json. This is not an all-version proof.
// Each call below still requires the actual instance ABI/owner/member contract.

static NSObject *HCLock(void) {
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    return lock;
}

// Canonical signed q16 cubePageId, not a guessed channel/page-name mapping.
static NSString *HCIdentifier(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *text = [[NSString alloc] initWithString:value];
    if (!text.length || text.length > 20) return nil;
    const char *bytes = text.UTF8String;
    if (!bytes || strlen(bytes) != text.length) return nil;
    NSUInteger start = bytes[0] == '-' ? 1 : 0;
    if (start == text.length) return nil;
    for (NSUInteger i = start; i < text.length; i++)
        if (bytes[i] < '0' || bytes[i] > '9') return nil;
    errno = 0;
    char *end = NULL;
    long long page = strtoll(bytes, &end, 10);
    if (errno == ERANGE || !end || *end) return nil;
    return [text isEqualToString:[NSString stringWithFormat:@"%lld", page]] ? text : nil;
}

// Caller holds HCLock. Validate the WHOLE persisted array; never repair it on read.
// A malformed value reads empty, but cannot be overwritten by a hide transaction.
static NSSet<NSString *> *HCReadHiddenLocked(BOOL *valid) {
    id raw = [NSUserDefaults.standardUserDefaults objectForKey:KS999HiddenHomeChannelIDsKey];
    *valid = raw == nil || [raw isKindOfClass:NSArray.class];
    if (!*valid || !raw) return [NSSet set];
    NSMutableSet *ids = [NSMutableSet set];
    for (id value in raw) {
        NSString *identifier = HCIdentifier(value);
        if (!identifier) { *valid = NO; return [NSSet set]; }
        [ids addObject:identifier]; // Unknown but valid stored IDs must survive.
    }
    return [ids copy];
}

static BOOL HCReadSortLocked(void) {
    id raw = [NSUserDefaults.standardUserDefaults objectForKey:KS999HomeChannelSortHiddenKey];
    return [raw isKindOfClass:NSNumber.class] ? [raw boolValue] : NO;
}

static void HCNotify(void) {
    // No snapshot payload: rapid writes notify readers of the latest state.
    // Always called after leaving HCLock; observers may synchronously reenter.
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:KS999HomeChannelPreferencesDidChangeNotification object:nil];
    });
}

NSSet<NSString *> *ks999_hiddenHomeChannelIDs(void) {
    @synchronized (HCLock()) {
        BOOL valid = NO;
        return HCReadHiddenLocked(&valid);
    }
}

BOOL ks999_isHomeChannelHidden(NSString *identifier) {
    NSString *key = HCIdentifier(identifier);
    return key && [ks999_hiddenHomeChannelIDs() containsObject:key];
}

BOOL ks999_setHomeChannelHidden(NSString *identifier, BOOL hidden) {
    if (!NSThread.isMainThread) return NO;
    NSString *key = HCIdentifier(identifier);
    if (!key) return NO;
    NSArray<NSDictionary<NSString *, id> *> *catalog = ks999_homeChannelCatalog();
    if (!catalog.count) return NO;
    NSMutableSet<NSString *> *known = [NSMutableSet set];
    for (NSDictionary *entry in catalog) [known addObject:entry[@"id"]];
    if (![known containsObject:key]) return NO; // Even unknown unhide cannot write.
    BOOL changed = NO;
    @synchronized (HCLock()) {
        BOOL valid = NO;
        NSSet<NSString *> *before = HCReadHiddenLocked(&valid); // Fresh, never cached.
        if (!valid) return NO;
        NSMutableSet<NSString *> *after = [before mutableCopy];
        if (hidden) [after addObject:key]; else [after removeObject:key];
        NSMutableSet<NSString *> *visible = [known mutableCopy];
        [visible minusSet:after];
        if (!visible.count) return NO; // Also guards a catalog shrink.
        changed = ![after isEqualToSet:before];
        if (changed) {
            NSArray *stored = [[after allObjects] sortedArrayUsingSelector:@selector(compare:)];
            [NSUserDefaults.standardUserDefaults setObject:stored forKey:KS999HiddenHomeChannelIDsKey];
        }
    }
    if (changed) HCNotify();
    return YES;
}

BOOL ks999_isHomeChannelSortHidden(void) {
    @synchronized (HCLock()) { return HCReadSortLocked(); }
}

void ks999_setHomeChannelSortHidden(BOOL hidden) {
    if (!NSThread.isMainThread) return;
    BOOL changed = NO;
    @synchronized (HCLock()) {
        changed = HCReadSortLocked() != !!hidden;
        if (changed) [NSUserDefaults.standardUserDefaults setBool:!!hidden forKey:KS999HomeChannelSortHiddenKey];
    }
    if (changed) HCNotify();
}

// Candidate directory reader below is read-only and keeps no native-object cache.
// Every private invocation first checks the INSTANCE method's exact arm64 ABI.
static BOOL HCABI(id object, SEL selector, const char *types) {
    Method method = object ? class_getInstanceMethod(object_getClass(object), selector) : NULL;
    return method && strcmp(method_getTypeEncoding(method), types) == 0;
}
static id HCObject(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    if (!HCABI(object, selector, "@16@0:8")) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}
static BOOL HCPage(id object, NSString *name, long long *out) {
    SEL selector = NSSelectorFromString(name);
    if (!HCABI(object, selector, "q16@0:8")) return NO;
    *out = ((long long (*)(id, SEL))objc_msgSend)(object, selector);
    return YES;
}
static BOOL HCExact(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return object && cls && object_getClass(object) == cls;
}
static BOOL HCKind(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return object && cls && [object isKindOfClass:cls];
}
static BOOL HCUnder(UIView *view, UIView *owner) {
    for (NSUInteger depth = 0; view && depth < 8; depth++, view = view.superview)
        if (view == owner) return YES;
    return NO;
}

static NSArray<NSDictionary<NSString *, id> *> *HCEntries(id config, NSArray *items) {
    if (!HCKind(config, @"KSCubeBoxPageConfig")) return nil;
    id children = HCObject(config, @"childrenConfig");
    if (![children isKindOfClass:NSArray.class] || [children count] < 1 ||
        [children count] > 32 || [children count] != items.count) return nil;
    NSMutableArray *entries = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSUInteger i = 0; i < items.count; i++) {
        id child = children[i], item = items[i];
        long long childPage = 0, itemPage = 0;
        if (!HCKind(child, @"KSCubeAtomicPageConfig") || HCObject(child, @"parent") != config ||
            !HCPage(child, @"cubePageId", &childPage) || !HCPage(item, @"cubePageId", &itemPage) ||
            childPage != itemPage) return nil;
        NSString *identifier = [NSString stringWithFormat:@"%lld", childPage];
        if ([seen containsObject:identifier]) return nil;
        id barConfig = HCObject(child, @"barConfig");
        if (!HCKind(barConfig, @"KSCubeBarItemConfig")) return nil;
        id title = HCObject(barConfig, @"title");
        if (![title isKindOfClass:NSString.class] || ![title length] ||
            ![[title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] length]) return nil;
        [seen addObject:identifier];
        // initWithString strips any mutable input; no config/item object escapes.
        [entries addObject:@{@"id": [[NSString alloc] initWithString:identifier],
                             @"title": [[NSString alloc] initWithString:title]}];
    }
    return [entries copy];
}

static NSArray<NSDictionary<NSString *, id> *> *HCCatalogForBox(UIViewController *box, UIWindow *window) {
    UIViewController *root = box.parentViewController;
    long long boxPage = 0, rootPage = 0, index = -1, selectedPage = 0;
    if (!HCExact(box, @"KSCubeBoxViewController") || !HCExact(root, @"KSCubeRootViewController") ||
        ![root.childViewControllers containsObject:box] ||
        !HCPage(box, @"cubePageId", &boxPage) || boxPage != 1 ||
        !HCPage(root, @"cubePageId", &rootPage) || rootPage != 200) return nil;
    UIView *boxView = box.viewIfLoaded, *rootView = root.viewIfLoaded;
    id top = HCObject(box, @"boxBarView");
    if (!boxView || !rootView || !HCExact(top, @"KSCubeRFTopBarView") ||
        ![top isKindOfClass:UIView.class] || [top superview] != boxView ||
        HCObject(top, @"boxVC") != box ||
        box.isBeingDismissed || root.isBeingDismissed || box.transitionCoordinator || root.transitionCoordinator) return @[];
    // Read eligibility is live ownership in the current window's controller tree,
    // not on-screen visibility. A pushed settings page detaches home views (nil
    // window) without invalidating their loaded config/owner relationship.
    if ((boxView.window && boxView.window != window) ||
        (rootView.window && rootView.window != window) ||
        ([top window] && [top window] != window)) return @[];
    id items = HCObject(top, @"viewItems");
    if (![items isKindOfClass:NSArray.class] || [items count] < 1 || [items count] > 32 ||
        !HCPage(box, @"selectedIndex", &index) || index < 0 || index >= (long long)[items count]) return @[];
    id selected = HCObject(box, @"selectedVC");
    if (![selected isKindOfClass:UIViewController.class] || [selected parentViewController] != box ||
        ![box.childViewControllers containsObject:selected] || !HCPage(selected, @"cubePageId", &selectedPage)) return @[];
    NSMutableSet *members = [NSMutableSet set];
    for (id item in items) {
        if (!HCExact(item, @"KSCubeHomeTopBarItemButton") || ![item isKindOfClass:UIView.class] ||
            !HCUnder(item, top)) return @[];
        NSValue *identity = [NSValue valueWithNonretainedObject:item];
        if ([members containsObject:identity]) return @[];
        [members addObject:identity];
    }
    long long itemPage = 0;
    if (!HCPage(items[(NSUInteger)index], @"cubePageId", &itemPage) || itemPage != selectedPage) return @[];
    id boxConfig = HCObject(box, @"cubeBoxPageConfig");
    id pageConfig = HCObject(box, @"cubePageConfig");
    // Runtime owns the latest complete native input while the live pager uses a
    // filtered subsequence. Never make hidden choices disappear from management.
    id currentConfig = boxConfig ?: pageConfig;
    NSArray *managed = ks999_homeChannelRuntimeCatalog(box, currentConfig);
    if (managed != nil) {
        if (boxConfig && pageConfig && boxConfig != pageConfig) return @[];
        return managed; // Empty means a known state lost its lease; no stale fallback.
    }
    // With no runtime state, both sources must still describe the unfiltered tree.
    // Both sources, when present, must agree. An invalid source cannot be bypassed.
    NSArray *a = boxConfig ? HCEntries(boxConfig, items) : nil;
    NSArray *b = pageConfig ? HCEntries(pageConfig, items) : nil;
    if ((boxConfig && !a) || (pageConfig && !b) || (a && b && ![a isEqualToArray:b])) return @[];
    return a ?: b ?: @[];
}

static BOOL HCVisit(UIViewController *controller, UIWindow *window, NSUInteger depth, NSUInteger *budget,
                    NSHashTable *seen, NSArray **result) {
    if (!controller || [seen containsObject:controller]) return YES;
    if (!*budget || depth > 16) return NO; // Never return a partial traversal result.
    --*budget;
    [seen addObject:controller];
    if (!controller.viewIfLoaded) return YES; // Never invokes -view or loadView.
    NSArray *candidate = HCCatalogForBox(controller, window);
    if (candidate) {
        if (!candidate.count || (*result && ![*result isEqualToArray:candidate])) return NO;
        *result = candidate; // Only immutable string/dictionary value copies.
    }
    NSArray *children = controller.childViewControllers;
    if (children.count > 64) return NO;
    for (UIViewController *child in children)
        if (!HCVisit(child, window, depth + 1, budget, seen, result)) return NO;
    return HCVisit(controller.presentedViewController, window, depth + 1, budget, seen, result);
}

NSArray<NSDictionary<NSString *, id> *> *ks999_homeChannelCatalog(void) {
    if (!NSThread.isMainThread) return @[];
    @try {
        NSArray *result = nil;
        NSUInteger budget = 256;
        NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality |
                                                           NSPointerFunctionsWeakMemory];
        if (@available(iOS 13.0, *)) {
            for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
                if (![scene isKindOfClass:UIWindowScene.class] ||
                    (scene.activationState != UISceneActivationStateForegroundActive &&
                     scene.activationState != UISceneActivationStateForegroundInactive)) continue;
                NSArray<UIWindow *> *windows = [(UIWindowScene *)scene windows];
                if (windows.count > 32) return @[];
                for (UIWindow *window in windows) {
                    if (window.hidden || window.alpha <= 0 || window.windowLevel != UIWindowLevelNormal) continue;
                    if (!HCVisit(window.rootViewController, window, 0, &budget, seen, &result)) return @[];
                }
            }
        }
        return result ?: @[];
    } @catch (__unused NSException *exception) {
        return @[];
    }
}
