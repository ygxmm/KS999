#import <objc/runtime.h>
#import "KS999Native.h"
#import "KS999SidebarEntry.h"
#import "KS999SettingsController.h"

static char ks999_sidebarItemKey;
static char ks999_sidebarNavigationKey;

@interface KS999SidebarNavigation : NSObject
@property (nonatomic, weak) UINavigationController *navigation;
@end
@implementation KS999SidebarNavigation
@end

BOOL ks999_isSidebarItem(id item) {
    return item && [objc_getAssociatedObject(item, &ks999_sidebarItemKey) boolValue];
}

id ks999_sidebarData(id original) {
    Class dataClass = NSClassFromString(@"KSUserProfileEntranceSidebar");
    Class groupClass = NSClassFromString(@"KSUserEntrance");
    Class itemClass = NSClassFromString(@"KSEntranceItem");
    if (!dataClass || !groupClass || !itemClass || !ks999_nativeSettingsAvailable() ||
        object_getClass(original) != dataClass) return original;
    KSUserProfileEntranceSidebar *data = original;
    NSArray *groups = data.bottomEntrances;
    if (![groups isKindOfClass:NSArray.class] || groups.count == 0) return original;
    NSMutableArray *replacementGroups = [groups mutableCopy];
    BOOL found = NO;
    for (NSUInteger index = 0; index < groups.count; index++) {
        KSUserEntrance *group = groups[index];
        if (object_getClass(group) != groupClass || ![group.entrances isKindOfClass:NSArray.class]) continue;
        NSMutableArray *items = [NSMutableArray array];
        KSEntranceItem *anchor = nil;
        for (id candidate in group.entrances) {
            if (ks999_isSidebarItem(candidate)) continue;
            [items addObject:candidate];
            if (object_getClass(candidate) == itemClass &&
                [((KSEntranceItem *)candidate).entranceType isEqualToString:@"setting"]) anchor = candidate;
        }
        if (!anchor) continue;
        if (found) return original; // Unknown duplicate native footer: do not guess.
        found = YES;
        KSEntranceItem *entry = [[itemClass alloc] init];
        entry.entranceType = @"com.ygxmm.ks999.sidebar";
        entry.entranceName = @"KS999";
        entry.entranceIcon = anchor.entranceIcon;
        entry.entranceDarkIcon = anchor.entranceDarkIcon;
        entry.actionType = anchor.actionType;
        objc_setAssociatedObject(entry, &ks999_sidebarItemKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [items addObject:entry];
        KSUserEntrance *replacement = [[groupClass alloc] init];
        replacement.entranceGroup = group.entranceGroup;
        replacement.style = group.style;
        replacement.groupTitle = group.groupTitle;
        replacement.groupType = group.groupType;
        replacement.entrances = items;
        replacementGroups[index] = replacement;
    }
    if (!found) return original;
    KSUserProfileEntranceSidebar *replacement = [[dataClass alloc] init];
    replacement.topEntrances = data.topEntrances;
    replacement.commonEntrances = data.commonEntrances;
    replacement.moreEntrance = data.moreEntrance;
    replacement.bundleID = data.bundleID;
    replacement.viewID = data.viewID;
    replacement.miniVersion = data.miniVersion;
    replacement.containerWidth = data.containerWidth;
    replacement.bottomEntrances = replacementGroups;
    return replacement;
}

void ks999_captureSidebarNavigation(UIViewController *owner, id item) {
    if (!ks999_isSidebarItem(item)) return;
    KS999SidebarNavigation *context = [KS999SidebarNavigation new];
    context.navigation = owner.navigationController;
    objc_setAssociatedObject(item, &ks999_sidebarNavigationKey, context, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void ks999_openSidebarSettings(id item) {
    KS999SidebarNavigation *context = objc_getAssociatedObject(item, &ks999_sidebarNavigationKey);
    UINavigationController *navigation = context.navigation;
    objc_setAssociatedObject(item, &ks999_sidebarNavigationKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // Native didSelectActionWithItem:nativeParams: runs after its animated sidebar dismissal.
    ks999_openSettings(navigation.topViewController);
}
