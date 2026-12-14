#import "KS999HomeChannelDirectory.h"
#import "KS999HomeChannelRuntime.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <errno.h>
#import <stdlib.h>
#include <string.h>

NSNotificationName const KS999HomeChannelCatalogDidChangeNotification =
    @"com.ygxmm.ks999.home_channel_catalog_changed";
NSString *const KS999HomeChannelCatalogStorageKey =
    @"com.ygxmm.ks999.home_channel_catalog_snapshot_v1";

static NSObject *HCDirectoryLock(void) {
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    return lock;
}

static NSArray<NSDictionary<NSString *, id> *> *HCDirectorySnapshot;
static BOOL HCDirectoryLoaded;
static BOOL HCDirectoryConfirmed;

static NSString *HCCanonicalIdentifier(id raw) {
    if (![raw isKindOfClass:NSString.class]) return nil;
    NSString *text = raw;
    if (!text.length || text.length > 20) return nil;
    const char *bytes = text.UTF8String;
    if (!bytes || strlen(bytes) != text.length) return nil;
    errno = 0;
    char *end = NULL;
    long long value = strtoll(bytes, &end, 10);
    if (errno == ERANGE || end != bytes + strlen(bytes)) return nil;
    NSString *canonical = [NSString stringWithFormat:@"%lld", value];
    return [canonical isEqualToString:text] ? text : nil;
}

static NSArray<NSDictionary<NSString *, id> *> *HCValidatedDirectory(id raw) {
    if (![raw isKindOfClass:NSArray.class]) return nil;
    NSArray *items = raw;
    if (items.count < 1 || items.count > 32) return nil;

    NSMutableSet<NSString *> *identifiers = [NSMutableSet setWithCapacity:items.count];
    NSMutableArray<NSDictionary<NSString *, id> *> *copy = [NSMutableArray arrayWithCapacity:items.count];
    for (id rawEntry in items) {
        if (![rawEntry isKindOfClass:NSDictionary.class]) return nil;
        NSDictionary *entry = rawEntry;
        if (entry.count != 2) return nil;
        NSString *identifier = HCCanonicalIdentifier(entry[@"id"]);
        id rawTitle = entry[@"title"];
        if (!identifier || [identifiers containsObject:identifier] ||
            ![rawTitle isKindOfClass:NSString.class]) return nil;
        NSString *title = rawTitle;
        if (!title.length || title.length > 256 ||
            ![title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) return nil;
        [identifiers addObject:identifier];
        [copy addObject:@{@"id": [identifier copy], @"title": [title copy]}];
    }
    return [copy copy];
}

static void HCLoadDirectoryLocked(void) {
    if (HCDirectoryLoaded) return;
    NSArray *stored = [NSUserDefaults.standardUserDefaults objectForKey:KS999HomeChannelCatalogStorageKey];
    HCDirectorySnapshot = HCValidatedDirectory(stored) ?: @[];
    HCDirectoryLoaded = YES;
    HCDirectoryConfirmed = NO;
}

NSArray<NSDictionary<NSString *, id> *> *ks999_homeChannelCatalog(void) {
    if (!NSThread.isMainThread) return @[];
    @synchronized (HCDirectoryLock()) {
        HCLoadDirectoryLocked();
        return HCDirectorySnapshot ?: @[];
    }
}

BOOL ks999_homeChannelCatalogIsConfirmed(void) {
    if (!NSThread.isMainThread) return NO;
    @synchronized (HCDirectoryLock()) {
        HCLoadDirectoryLocked();
        return HCDirectoryConfirmed;
    }
}

static void HCNotifyDirectory(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:KS999HomeChannelCatalogDidChangeNotification
                                                          object:nil];
    });
}

void ks999_invalidateHomeChannelCatalog(void) {
    if (!NSThread.isMainThread) return;
    BOOL wasConfirmed = NO;
    @synchronized (HCDirectoryLock()) {
        HCLoadDirectoryLocked();
        wasConfirmed = HCDirectoryConfirmed;
        HCDirectoryConfirmed = NO;
    }
    if (wasConfirmed) HCNotifyDirectory();
}

void ks999_acceptHomeChannelCatalog(NSArray<NSDictionary<NSString *, id> *> *catalog) {
    if (!NSThread.isMainThread || !catalog) return;
    NSArray<NSDictionary<NSString *, id> *> *validated = HCValidatedDirectory(catalog);
    if (!validated.count) return;

    BOOL changed = NO;
    BOOL becameConfirmed = NO;
    @synchronized (HCDirectoryLock()) {
        HCLoadDirectoryLocked();
        changed = ![HCDirectorySnapshot isEqualToArray:validated];
        becameConfirmed = !HCDirectoryConfirmed;
        if (changed) {
            HCDirectorySnapshot = validated;
            [NSUserDefaults.standardUserDefaults setObject:validated forKey:KS999HomeChannelCatalogStorageKey];
        }
        HCDirectoryConfirmed = YES;
    }

    if (changed || becameConfirmed) HCNotifyDirectory();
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
    return owner && [view isDescendantOfView:owner];
}

static NSArray<NSDictionary<NSString *, id> *> *HCEntries(id config, NSArray *items) {
    if (!HCKind(config, @"KSCubeBoxPageConfig")) return nil;
    id children = HCObject(config, @"childrenConfig");
    if (![children isKindOfClass:NSArray.class] || [children count] < 1 ||
        [children count] > 32 || (items && [children count] != items.count)) return nil;
    NSMutableArray *entries = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSUInteger i = 0; i < [children count]; i++) {
        id child = children[i], item = items ? items[i] : nil;
        long long childPage = 0, itemPage = 0;
        if (!HCKind(child, @"KSCubeAtomicPageConfig") || HCObject(child, @"parent") != config ||
            !HCPage(child, @"cubePageId", &childPage) ||
            (items && (!HCPage(item, @"cubePageId", &itemPage) || childPage != itemPage))) return nil;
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
        !HCPage(box, @"cubePageId", &boxPage) || boxPage != 1 ||
        !HCPage(root, @"cubePageId", &rootPage) || rootPage != 200) return nil;
    UIView *boxView = box.viewIfLoaded, *rootView = root.viewIfLoaded;
    id top = HCObject(box, @"boxBarView");
    if (!boxView || !rootView || !HCExact(top, @"KSCubeRFTopBarView") ||
        ![top isKindOfClass:UIView.class] || [top superview] != boxView ||
        HCObject(top, @"boxVC") != box ||
        box.isBeingDismissed || root.isBeingDismissed || box.transitionCoordinator || root.transitionCoordinator) return @[];
    // Pushed settings can detach the home view while retaining its live configuration.
    if ((boxView.window && boxView.window != window) ||
        (rootView.window && rootView.window != window) ||
        ([top window] && [top window] != window)) return @[];
    id items = HCObject(top, @"viewItems");
    if (![items isKindOfClass:NSArray.class] || [items count] < 1 || [items count] > 32 ||
        !HCPage(box, @"selectedIndex", &index) || index < 0 || index >= (long long)[items count]) return @[];
    id selected = HCObject(box, @"selectedVC");
    if (![selected isKindOfClass:UIViewController.class] || [selected parentViewController] != box ||
        !HCPage(selected, @"cubePageId", &selectedPage)) return @[];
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

// Use the current native node by identity. Before the first home mount on
// 10118, subNodesMap already owns a configured, unparented box at the launch
// slot. Never assume another slot is home when the identity checks disagree.
NSArray<NSDictionary<NSString *, id> *> *ks999_readLiveHomeChannelCatalog(void) {
    if (!NSThread.isMainThread) return @[];
    @try {
        UIViewController *root = ks999_homeChannelRoot();
        long long page = 0, index = -1;
        if (!HCExact(root, @"KSCubeRootViewController") || !HCPage(root, @"cubePageId", &page) ||
            page != 200 || root.transitionCoordinator || root.isBeingDismissed) return @[];
        id parent = HCObject(root, @"cubeBoxPageConfig");
        if (!parent || HCObject(root, @"cubePageConfig") != parent) return @[];
        NSArray *children = HCObject(parent, @"childrenConfig");
        if (![children isKindOfClass:NSArray.class] || !children.count || children.count > 32) return @[];
        UIViewController *box = ks999_boundHomeChannelBox(root);
        // Only the home entry is a box. Sibling tabs may be atomic configs.
        // Use the native array position, not an unverified private index getter.
        id config = nil;
        for (NSUInteger i = 0; i < children.count; ++i) {
            id candidate = children[i];
            long long candidatePage = 0;
            if (!HCPage(candidate, @"cubePageId", &candidatePage)) return @[];
            if (candidatePage != 1) continue;
            if (config) return @[];
            config = candidate;
            index = (long long)i;
        }
        if (!HCKind(config, @"KSCubeBoxPageConfig") || HCObject(config, @"parent") != parent ||
            index < 0 || children[(NSUInteger)index] != config) return @[];
        if (!box) {
            NSDictionary *nodes = HCObject(root, @"subNodesMap");
            if (![nodes isKindOfClass:NSDictionary.class]) return @[];
            box = nodes[@(index)];
        }
        if (!HCExact(box, @"KSCubeBoxViewController") || !HCPage(box, @"cubePageId", &page) || page != 1 ||
            HCObject(box, @"cubeBoxPageConfig") != config || HCObject(box, @"cubePageConfig") != config) return @[];
        if (!box.parentViewController && !box.viewIfLoaded) {
            // Never promote a stale filtered list when a managed box is detached.
            NSArray *managed = ks999_homeChannelRuntimeCatalog(box, config);
            if (managed != nil) return managed;
            NSArray *initial = HCEntries(config, nil);
            return initial && ks999_homeChannelRoot() == root && HCObject(config, @"parent") == parent &&
                HCObject(box, @"cubeBoxPageConfig") == config ? initial : @[];
        }
        if (box.parentViewController != root) return @[];
        UIWindow *window = root.viewIfLoaded.window ?: root.navigationController.viewIfLoaded.window;
        if (!window) return @[];
        return HCCatalogForBox(box, window) ?: @[];
    } @catch (__unused NSException *exception) { return @[]; }
}
