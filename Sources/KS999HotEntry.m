#import "KS999HotEntry.h"
#import "KS999HotEntryNative.h"
#import "KS999Config.h"
#import <objc/message.h>
#include <string.h>

// Main-thread-only weak observations, never a cache of feed/model/layout state.
static NSHashTable *ks999_hotEntryProviders;
static BOOL ks999_hotEntryRefreshing;
static BOOL ks999_hotEntryRefreshPending;

BOOL ks999_hotEntryMethodMatches(Method method, const char *returnType) {
    if (!method || !returnType || method_getNumberOfArguments(method) != 2) return NO;
    char result[128] = {0}, selfType[128] = {0}, commandType[128] = {0};
    method_getReturnType(method, result, sizeof(result));
    method_getArgumentType(method, 0, selfType, sizeof(selfType));
    method_getArgumentType(method, 1, commandType, sizeof(commandType));
    return strcmp(result, returnType) == 0 && strcmp(selfType, @encode(id)) == 0 &&
        strcmp(commandType, @encode(SEL)) == 0;
}

static BOOL ks999_hotEntryIs(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return object && cls && [object isKindOfClass:cls];
}

static BOOL ks999_hotEntryCanCall(id object, SEL selector, const char *returnType) {
    return object && ks999_hotEntryMethodMatches(
        class_getInstanceMethod(object_getClass(object), selector), returnType);
}

static id ks999_hotEntryObject(id object, SEL selector) {
    if (!ks999_hotEntryCanCall(object, selector, @encode(id))) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

// Resolve the current owner every time; no root tab, navigation or page restriction.
static id ks999_hotEntryCurrentGroup(id provider) {
    if (!ks999_hotEntryIs(provider, @"KSSlideBottomCommonEntryProvider")) return nil;
    id group = ks999_hotEntryObject(provider, @selector(modelListener));
    if (!ks999_hotEntryIs(group, @"KSSlideGroup") ||
        !ks999_hotEntryCanCall(group, @selector(reloadData), @encode(void))) return nil;
    id providers = ks999_hotEntryObject(group, @selector(providers));
    if (![providers isKindOfClass:NSArray.class] ||
        [providers indexOfObjectIdenticalTo:provider] == NSNotFound ||
        ks999_hotEntryObject(provider, @selector(modelListener)) != group) return nil;
    return group;
}

id ks999_filterHotEntryModel(id provider, id originalModel) {
    if (!NSThread.isMainThread) return originalModel;
    @try {
        if (!ks999_hotEntryIs(provider, @"KSSlideBottomCommonEntryProvider") ||
            !ks999_hotEntryCanCall(provider, @selector(getModel), @encode(id))) return originalModel;
        if (!ks999_hotEntryProviders) ks999_hotEntryProviders = [NSHashTable weakObjectsHashTable];
        [ks999_hotEntryProviders addObject:provider];
        if (!ks999_isHotEntryHiddenEnabled() || !originalModel) return originalModel;
        if (!ks999_hotEntryIs(originalModel, @"KSSlideBottomCommonEntryModel") ||
            ks999_hotEntryObject(provider, @selector(elementModel)) != originalModel ||
            !ks999_hotEntryCurrentGroup(provider)) return originalModel;
        id feed = ks999_hotEntryObject(provider, @selector(feed));
        if (!ks999_hotEntryIs(feed, @"KSFeed")) return originalModel;
        id meta = ks999_hotEntryObject(feed, @selector(photoMeta));
        if (!ks999_hotEntryIs(meta, @"KSPhotoMeta")) return originalModel;
        id info = ks999_hotEntryObject(meta, @selector(bottomEntryInfo));
        if (!ks999_hotEntryIs(info, @"KSBottomEntryInfo") ||
            !ks999_hotEntryCanCall(info, @selector(bottomBizType), @encode(long long))) return originalModel;
        long long sourceType = ((long long (*)(id, SEL))objc_msgSend)(info, @selector(bottomBizType));
        // Only source 4 is proven. In particular 14, 38 and every unknown type survive.
        if (sourceType != 4 || ks999_hotEntryObject(provider, @selector(feed)) != feed ||
            ks999_hotEntryObject(feed, @selector(photoMeta)) != meta ||
            ks999_hotEntryObject(meta, @selector(bottomEntryInfo)) != info ||
            ks999_hotEntryObject(provider, @selector(elementModel)) != originalModel) return originalModel;
        // An info object may be reused in place by a getter during the checks above.
        if (!ks999_hotEntryCanCall(info, @selector(bottomBizType), @encode(long long)) ||
            ((long long (*)(id, SEL))objc_msgSend)(info, @selector(bottomBizType)) != 4) return originalModel;
        return nil; // Native group exclusion owns author/caption/right-controls reflow.
    } @catch (__unused NSException *exception) {
        return originalModel;
    }
}

void ks999_refreshHotEntryGroups(void) {
    if (!NSThread.isMainThread) return;
    ks999_hotEntryRefreshPending = YES;
    if (ks999_hotEntryRefreshing) return;
    ks999_hotEntryRefreshing = YES;
    @try {
        // At most one catch-up pass for a synchronous toggle inside native reload.
        // If callbacks keep toggling, pending survives for the next explicit refresh;
        // a later native getModel always reads the current preference independently.
        for (unsigned pass = 0; pass < 2 && ks999_hotEntryRefreshPending; pass++) {
            ks999_hotEntryRefreshPending = NO;
            NSHashTable *groups = [NSHashTable hashTableWithOptions:
                NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality];
            for (id provider in ks999_hotEntryProviders.allObjects) {
                @try {
                    id group = ks999_hotEntryCurrentGroup(provider);
                    if (!group || [groups containsObject:group]) continue;
                    [groups addObject:group];
                    ((void (*)(id, SEL))objc_msgSend)(group, @selector(reloadData));
                } @catch (__unused NSException *exception) {
                    // Incompatible/stale providers never block the other native owners.
                }
            }
        }
    } @finally {
        ks999_hotEntryRefreshing = NO;
    }
}
