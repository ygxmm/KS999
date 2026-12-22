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

// Only the exact native provider owns this fixed slot, not sibling/subclass providers.
static BOOL ks999_hotEntryIsProvider(id provider) {
    Class cls = NSClassFromString(@"KSSlideBottomCommonEntryProvider");
    return provider && cls && object_getClass(provider) == cls;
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
static id ks999_slideCurrentGroup(id provider) {
    id group = ks999_hotEntryObject(provider, @selector(modelListener));
    if (!ks999_hotEntryIs(group, @"KSSlideGroup") ||
        !ks999_hotEntryCanCall(group, @selector(reloadData), @encode(void))) return nil;
    id providers = ks999_hotEntryObject(group, @selector(providers));
    if (![providers isKindOfClass:NSArray.class] ||
        [providers indexOfObjectIdenticalTo:provider] == NSNotFound ||
        ks999_hotEntryObject(provider, @selector(modelListener)) != group) return nil;
    return group;
}

static id ks999_hotEntryCurrentGroup(id provider) {
    return ks999_hotEntryIsProvider(provider) ? ks999_slideCurrentGroup(provider) : nil;
}

void ks999_reloadSlideProviderGroups(NSHashTable *providers, BOOL (*matches)(id)) {
    if (!NSThread.isMainThread || !matches) return;
    NSHashTable *groups = [NSHashTable hashTableWithOptions:
        NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality];
    for (id provider in providers.allObjects) {
        @try {
            if (!matches(provider)) continue;
            id group = ks999_slideCurrentGroup(provider);
            if (!group || [groups containsObject:group]) continue;
            [groups addObject:group];
            ((void (*)(id, SEL))objc_msgSend)(group, @selector(reloadData));
        } @catch (__unused NSException *exception) {
            // 一个已复用或失效的分组不影响其他分组。
        }
    }
}

id ks999_filterHotEntryModel(id provider, id originalModel) {
    if (!NSThread.isMainThread) return originalModel;
    @try {
        if (!ks999_hotEntryIsProvider(provider) ||
            !ks999_hotEntryCanCall(provider, @selector(getModel), @encode(id))) return originalModel;
        if (!ks999_hotEntryProviders) ks999_hotEntryProviders = [NSHashTable weakObjectsHashTable];
        [ks999_hotEntryProviders addObject:provider];
        if (!ks999_isHotEntryHiddenEnabled() || !originalModel) return originalModel;
        if (!ks999_hotEntryIs(originalModel, @"KSSlideBottomCommonEntryModel") ||
            ks999_hotEntryObject(provider, @selector(elementModel)) != originalModel) return originalModel;
        id group = ks999_hotEntryCurrentGroup(provider);
        if (!group || ks999_hotEntryObject(provider, @selector(elementModel)) != originalModel) return originalModel;
        // Scope is this provider's current native slot, never a business-type allowlist.
        // Recheck owner/model after getters: stale bindings or a nested off toggle fail open.
        if (ks999_hotEntryCurrentGroup(provider) != group ||
            ks999_hotEntryObject(provider, @selector(elementModel)) != originalModel ||
            !ks999_isHotEntryHiddenEnabled()) return originalModel;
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
            ks999_reloadSlideProviderGroups(ks999_hotEntryProviders, ks999_hotEntryIsProvider);
        }
    } @finally {
        ks999_hotEntryRefreshing = NO;
    }
}
