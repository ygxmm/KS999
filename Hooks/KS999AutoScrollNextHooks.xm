#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>
#import "KS999Config.h"
#import "KS999AutoScrollNextPolicy.h"

/*
 * Kuaishou 14.11.20 / build 10129 native module assembly and transition sync.
 * Native feed completion, prompt eligibility and navigation remain authoritative.
 * This optional layer authorizes the two per-instance TipsManager flags and,
 * while enabled, grants only the normal-screen permission gate on the three
 * validated page/actor classes; it never synthesizes playback/swipes.
 */
static BOOL ks999_autoScrollNextHasEncoding(Class cls, SEL selector,
                                              BOOL classMethod,
                                              const char *expected) {
    if (!cls || !selector || !expected) return NO;
    Method method = classMethod ? class_getClassMethod(cls, selector)
                                : class_getInstanceMethod(cls, selector);
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, expected) == 0;
}

/* Cache validated selectors by the actual receiver Class, never by an object's
 * address. Dispatch remains objc_msgSend so later native swizzles keep working.
 * All cache/association access is inside the enhancement exception boundary.
 */
typedef id (*KS999AutoScrollNextManagerIMP)(id, SEL);
typedef BOOL (*KS999AutoScrollNextBoolGetterIMP)(id, SEL);
typedef void (*KS999AutoScrollNextSetterIMP)(id, SEL, BOOL);

@interface KS999AutoScrollNextInterface : NSObject {
@public
    Class receiverClass;
    SEL managerSelector;
    SEL feedSelector;
    SEL getters[KS999AutoScrollNextFlagCount];
    SEL setters[KS999AutoScrollNextFlagCount];
    BOOL valid;
}
@end
@implementation KS999AutoScrollNextInterface
@end

@interface KS999AutoScrollNextBinding : NSObject {
@public
    KS999AutoScrollNextPolicy policy;
}
@property (nonatomic, weak) id manager;
@property (nonatomic, copy) NSString *feedID;
@property (nonatomic, strong) KS999AutoScrollNextInterface *interface;
@end
@implementation KS999AutoScrollNextBinding
@end

@interface KS999AutoScrollNextState : NSObject
@property (nonatomic, strong) NSMutableArray<KS999AutoScrollNextBinding *> *bindings;
@property (nonatomic, strong) KS999AutoScrollNextInterface *interface;
@property (nonatomic, assign) BOOL synchronizing;
@end
@implementation KS999AutoScrollNextState
@end

static char ks999_autoScrollNextStateKey;
static char ks999_autoScrollNextModuleInterfaceKey;
static char ks999_autoScrollNextManagerInterfaceKey;
static Class ks999_autoScrollNextModuleClass;
static Class ks999_autoScrollNextTipsClass;
static Class ks999_autoScrollNextComponentManagerClass;
static Class ks999_autoScrollNextControllerClass;
static Class ks999_autoScrollNextItemClass;

@interface KS999AutoScrollNextAssemblyBinding : NSObject {
@public
    KS999AutoScrollNextAssemblyState assembly;
}
@property (nonatomic, weak) id moduleContext;
@end
@implementation KS999AutoScrollNextAssemblyBinding
@end

/* Context scope only reserves in-flight work. It never owns a native module or
 * manager, and a different context cannot inherit another owner's reservation.
 */
@interface KS999AutoScrollNextAssemblyContext : NSObject {
@public
    bool pending;
}
@end
@implementation KS999AutoScrollNextAssemblyContext
@end

static char ks999_autoScrollNextAssemblyBindingKey;
static char ks999_autoScrollNextAssemblyContextKey;

static KS999AutoScrollNextInterface *ks999_autoScrollNextModuleInterface(Class cls) {
    if (!cls) return nil;
    @synchronized (cls) {
        KS999AutoScrollNextInterface *interface =
            objc_getAssociatedObject(cls, &ks999_autoScrollNextModuleInterfaceKey);
        if (!interface) {
            interface = [KS999AutoScrollNextInterface new];
            interface->receiverClass = cls;
            interface->managerSelector = sel_registerName("manager");
            interface->feedSelector = sel_registerName("currentFeed");
            interface->valid = ks999_autoScrollNextHasEncoding(
                cls, interface->managerSelector, NO, "@16@0:8") &&
                ks999_autoScrollNextHasEncoding(
                cls, interface->feedSelector, NO, "@16@0:8");
            objc_setAssociatedObject(cls, &ks999_autoScrollNextModuleInterfaceKey,
                                     interface, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return interface;
    }
}

static KS999AutoScrollNextInterface *ks999_autoScrollNextManagerInterface(Class cls) {
    if (!cls) return nil;
    @synchronized (cls) {
        KS999AutoScrollNextInterface *interface =
            objc_getAssociatedObject(cls, &ks999_autoScrollNextManagerInterfaceKey);
        if (!interface) {
            interface = [KS999AutoScrollNextInterface new];
            interface->receiverClass = cls;
            interface->getters[0] = sel_registerName("enableSwitchNext");
            interface->getters[1] = sel_registerName("enableOpenAutoPlayNext");
            interface->feedSelector = sel_registerName("feed");
            interface->setters[0] = sel_registerName("setEnableSwitchNext:");
            interface->setters[1] = sel_registerName("setEnableOpenAutoPlayNext:");
            BOOL expectedClass = NO;
            for (Class candidate = cls; candidate; candidate = class_getSuperclass(candidate)) {
                if (candidate == ks999_autoScrollNextTipsClass) { expectedClass = YES; break; }
            }
            interface->valid = expectedClass &&
                ks999_autoScrollNextHasEncoding(cls, interface->feedSelector, NO, "@16@0:8");
            for (unsigned i = 0; i < KS999AutoScrollNextFlagCount; ++i) {
                interface->valid = interface->valid &&
                    ks999_autoScrollNextHasEncoding(cls, interface->getters[i], NO, "B16@0:8") &&
                    ks999_autoScrollNextHasEncoding(cls, interface->setters[i], NO, "v20@0:8B16");
            }
            objc_setAssociatedObject(cls, &ks999_autoScrollNextManagerInterfaceKey,
                                     interface, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return interface;
    }
}

/* Existing native instances own their own lifecycle, including delay/lazy ones
 * first seen through the two existing module methods. This flag helper never
 * constructs a module; only the native component loader does that below.
 */
static KS999AutoScrollNextState *ks999_autoScrollNextTagModule(id module) {
    KS999AutoScrollNextState *state =
        objc_getAssociatedObject(module, &ks999_autoScrollNextStateKey);
    if (!state) {
        state = [KS999AutoScrollNextState new];
        state.bindings = [NSMutableArray new];
        objc_setAssociatedObject(module, &ks999_autoScrollNextStateKey, state,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

typedef struct {
    __unsafe_unretained id manager;
    __unsafe_unretained KS999AutoScrollNextInterface *interface;
} KS999AutoScrollNextNativeIO;

static bool ks999_autoScrollNextRead(void *context, unsigned flag, bool *value) {
    KS999AutoScrollNextNativeIO *io = (KS999AutoScrollNextNativeIO *)context;
    @try {
        *value = ((KS999AutoScrollNextBoolGetterIMP)objc_msgSend)(
            io->manager, io->interface->getters[flag]);
        return true;
    } @catch (__unused NSException *exception) {
        return false;
    }
}

static bool ks999_autoScrollNextWrite(void *context, unsigned flag, bool value) {
    KS999AutoScrollNextNativeIO *io = (KS999AutoScrollNextNativeIO *)context;
    @try {
        ((KS999AutoScrollNextSetterIMP)objc_msgSend)(
            io->manager, io->interface->setters[flag], (BOOL)value);
        return true;
    } @catch (__unused NSException *exception) {
        return false;
    }
}

static BOOL ks999_autoScrollNextSyncBinding(KS999AutoScrollNextBinding *binding,
                                           id manager, BOOL enabled) {
    Class cls = object_getClass(manager);
    KS999AutoScrollNextInterface *interface = binding.interface;
    if (!interface || interface->receiverClass != cls) {
        interface = ks999_autoScrollNextManagerInterface(cls);
        binding.interface = interface;
    }
    if (!interface || !interface->valid) return NO;
    KS999AutoScrollNextNativeIO nativeIO = { manager, interface };
    KS999AutoScrollNextIO io = {
        (__bridge const void *)manager, &nativeIO,
        ks999_autoScrollNextRead, ks999_autoScrollNextWrite
    };
    return ks999_autoScrollNextPolicySync(&binding->policy, enabled, &io);
}

/* Logical feed identity is deliberately separate from manager/feed object
 * identity. Both logical-ID getters must have the validated object-return ABI,
 * return nonempty NSStrings, and agree before the adapter accepts a boundary.
 * Callers contain all enhancement exceptions; invalid/mismatched IDs fail closed.
 */
static NSString *ks999_autoScrollNextReadStringIdentity(id object, const char *name) {
    @try {
        SEL selector = sel_registerName(name);
        if (!object || !ks999_autoScrollNextHasEncoding(
                object_getClass(object), selector, NO, "@16@0:8")) return nil;
        id value = ((KS999AutoScrollNextManagerIMP)objc_msgSend)(object, selector);
        if (![value isKindOfClass:[NSString class]] ||
            [(NSString *)value length] == 0) return nil;
        return [(NSString *)value copy];
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

static NSString *ks999_autoScrollNextReadFeedID(id module, id manager,
                                                 BOOL *identitiesValid,
                                                 BOOL *identitiesMatch) {
    if (identitiesValid) *identitiesValid = NO;
    if (identitiesMatch) *identitiesMatch = NO;
    @try {
        KS999AutoScrollNextInterface *moduleInterface =
            ks999_autoScrollNextModuleInterface(object_getClass(module));
        KS999AutoScrollNextInterface *managerInterface =
            ks999_autoScrollNextManagerInterface(object_getClass(manager));
        if (!moduleInterface || !moduleInterface->valid ||
            !managerInterface || !managerInterface->valid) return nil;
        id moduleFeed = ((KS999AutoScrollNextManagerIMP)objc_msgSend)(
            module, moduleInterface->feedSelector);
        id managerFeed = ((KS999AutoScrollNextManagerIMP)objc_msgSend)(
            manager, managerInterface->feedSelector);
        NSString *moduleID = ks999_autoScrollNextReadStringIdentity(
            moduleFeed, "feedIdString");
        NSString *managerID = ks999_autoScrollNextReadStringIdentity(
            managerFeed, "feedIdString");
        BOOL valid = moduleID != nil && managerID != nil;
        BOOL match = valid && [moduleID isEqualToString:managerID];
        if (identitiesValid) *identitiesValid = valid;
        if (identitiesMatch) *identitiesMatch = match;
        return match ? moduleID : nil;
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

/* The only state/restore path. Manager identity is a weak live binding; each
 * OFF completes compare-before-return work on that exact manager. A replacement
 * gets a fresh policy, and retired managers never lend their snapshot to it.
 * Only the post-%orig item-change boundary can rearm a same-manager policy, and
 * only for two valid, matching logical IDs different from the remembered ID.
 * No enhancement exception is allowed to cross into the native hook body.
 */
static BOOL ks999_autoScrollNextSyncNativeModule(id module,
                                                  BOOL allowFeedRearm) {
    @try {
        if (!module) return NO;
        @synchronized (module) {
            KS999AutoScrollNextState *state = ks999_autoScrollNextTagModule(module);
            if (state.synchronizing) return YES;
            state.synchronizing = YES;
            @try {
                BOOL enabled = ks999_isAutoScrollNextEnabled();
                if (!enabled && state.bindings.count == 0) return YES;
                Class cls = object_getClass(module);
                KS999AutoScrollNextInterface *interface = state.interface;
                if (!interface || interface->receiverClass != cls) {
                    interface = ks999_autoScrollNextModuleInterface(cls);
                    state.interface = interface;
                }
                id manager = nil;
                BOOL managerAvailable = interface && interface->valid;
                @try {
                    if (managerAvailable)
                        manager = ((KS999AutoScrollNextManagerIMP)objc_msgSend)(
                            module, interface->managerSelector);
                } @catch (__unused NSException *exception) {
                    managerAvailable = NO;
                }
                /* An unavailable getter does not prove that an ON manager was
                 * replaced. OFF can still return the old live binding safely.
                 */
                if (enabled && !managerAvailable) return NO;
                BOOL ok = YES;
                KS999AutoScrollNextBinding *current = nil;
                for (KS999AutoScrollNextBinding *binding in [state.bindings copy]) {
                    id liveManager = binding.manager;
                    if (!liveManager) {
                        [state.bindings removeObjectIdenticalTo:binding];
                        continue; // Weak identity also prevents address-reuse matches.
                    }
                    BOOL isCurrent = liveManager == manager;
                    if (isCurrent) current = binding;
                    if (enabled && isCurrent && allowFeedRearm) {
                        BOOL identitiesValid = NO, identitiesMatch = NO;
                        NSString *feedID = ks999_autoScrollNextReadFeedID(
                            module, liveManager, &identitiesValid, &identitiesMatch);
                        BOOL identityChanged = feedID && binding.feedID &&
                            ![feedID isEqualToString:binding.feedID];
                        if (ks999_autoScrollNextPolicyRebind(
                                &binding->policy, identitiesValid, identitiesMatch,
                                identityChanged))
                            binding.feedID = feedID;
                    }
                    if (!ks999_autoScrollNextSyncBinding(binding, liveManager,
                                                         enabled && isCurrent)) ok = NO;
                    if ((!enabled || !isCurrent) &&
                        !ks999_autoScrollNextHasDirty(&binding->policy)) {
                        [state.bindings removeObjectIdenticalTo:binding];
                    }
                }
                if (enabled && manager && !current) {
                    KS999AutoScrollNextBinding *binding = [KS999AutoScrollNextBinding new];
                    binding.manager = manager;
                    BOOL identitiesValid = NO, identitiesMatch = NO;
                    NSString *feedID = ks999_autoScrollNextReadFeedID(
                        module, manager, &identitiesValid, &identitiesMatch);
                    if (identitiesValid && identitiesMatch) binding.feedID = feedID;
                    /* Publish before the first setter: even a partial update
                     * remains reachable by the next OFF/manager replacement.
                     */
                    [state.bindings addObject:binding];
                    if (!ks999_autoScrollNextSyncBinding(binding, manager, YES)) ok = NO;
                }
                return ok && (!enabled || manager != nil);
            } @finally {
                state.synchronizing = NO;
            }
        }
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

/* PID 8629, 14.11.20/10129: the live feed has no legacy initializer/modules;
 * Groot owns 174 components. Its loadComponents: constructs from Item.cls,
 * honors native degrade/disabled/init/setup/modInit, then strongly adopts at the
 * TAIL. There is no hasInited guard here, even for the SAME Item. The inactive
 * legacy entry was removed rather than manually constructing native modules.
 * Descriptor creation below is NOT module construction; native lifecycle and
 * deallocation remain entirely with this manager. No stage flags are a proof
 * of class uniqueness, and no lazy service lookup is performed.
 */
static BOOL ks999_autoScrollNextReadObject(id object, const char *name, id *value) {
    SEL selector = sel_registerName(name);
    if (!object || !ks999_autoScrollNextHasEncoding(
            object_getClass(object), selector, NO, "@16@0:8")) return NO;
    *value = ((KS999AutoScrollNextManagerIMP)objc_msgSend)(object, selector);
    return YES; // Preparation/post-adoption callers contain enhancement throws.
}

static BOOL ks999_autoScrollNextIsTargetClass(Class cls) {
    for (Class candidate = cls; candidate; candidate = class_getSuperclass(candidate))
        if (candidate == ks999_autoScrollNextModuleClass) return YES;
    return NO;
}

static BOOL ks999_autoScrollNextReadItemClass(id item, Class *value) {
    SEL selector = sel_registerName("cls");
    /* #16@0:8 is the EXPECTED Class getter ABI, not a claimed live observation.
     * Unknown encodings fail open to the original native input, without calls.
     */
    if (![item isKindOfClass:ks999_autoScrollNextItemClass] ||
        !ks999_autoScrollNextHasEncoding(object_getClass(item), selector, NO,
                                         "#16@0:8")) return NO;
    Class cls = ((Class (*)(id, SEL))objc_msgSend)(item, selector);
    if (!object_isClass(cls)) return NO;
    *value = cls;
    return YES;
}

static BOOL ks999_autoScrollNextReadCollections(id owner, id moduleContext,
                                                NSArray **components,
                                                NSDictionary **services) {
    id owned = nil, serviceBus = nil, registered = nil;
    if (!ks999_autoScrollNextReadObject(owner, "components", &owned) ||
        (owned && ![owned isKindOfClass:[NSArray class]]) ||
        !ks999_autoScrollNextReadObject(moduleContext, "serviceBus", &serviceBus)) return NO;
    if (serviceBus &&
        !ks999_autoScrollNextReadObject(serviceBus, "allServicesDict", &registered)) return NO;
    if (registered && ![registered isKindOfClass:[NSDictionary class]]) return NO;
    *components = owned;
    *services = registered;
    return YES;
}

static BOOL ks999_autoScrollNextTargetInCollection(NSArray *objects) {
    for (id object in objects)
        if ([object isKindOfClass:ks999_autoScrollNextModuleClass]) return YES;
    return NO;
}

static void ks999_autoScrollNextFinishAssembly(KS999AutoScrollNextAssemblyBinding *binding,
                                               KS999AutoScrollNextAssemblyContext *scope,
                                               BOOL ownsPending) {
    if (!binding || !scope) return;
    ks999_autoScrollNextAssemblyEnd(&binding->assembly, &scope->pending, ownsPending);
}

static id ks999_autoScrollNextPrepareComponents(id owner, id items,
    KS999AutoScrollNextAssemblyBinding **outBinding,
    KS999AutoScrollNextAssemblyContext **outScope, BOOL *ownsPending) {
    if (!NSThread.isMainThread) return items;
    BOOL enabled = ks999_isAutoScrollNextEnabled();
    KS999AutoScrollNextAssemblyBinding *binding =
        objc_getAssociatedObject(owner, &ks999_autoScrollNextAssemblyBindingKey);
    if (!ks999_autoScrollNextAssemblyShouldInspect(
            enabled, binding ? &binding->assembly : NULL)) return items;
    /* Pristine OFF stops above: no context/components/service/Item getters,
     * descriptors, state allocation, flag reads/setters or configuration edits.
     */
    if (![owner isKindOfClass:ks999_autoScrollNextComponentManagerClass] ||
        ![items isKindOfClass:[NSArray class]] ||
        !ks999_autoScrollNextHasEncoding(object_getClass(owner),
            sel_registerName("loadComponents:"), NO, "v24@0:8@16")) return items;
    id factoryContext = nil, moduleContext = nil, nativeOwner = nil;
    if (!ks999_autoScrollNextReadObject(owner, "context", &factoryContext) ||
        !ks999_autoScrollNextReadObject(factoryContext, "moduleContext", &moduleContext) ||
        ![moduleContext isKindOfClass:ks999_autoScrollNextControllerClass] ||
        !ks999_autoScrollNextReadObject(moduleContext, "componentManager", &nativeOwner) ||
        nativeOwner != owner) return items;
    if (binding && binding.moduleContext != moduleContext) {
        if (!enabled) return items; // Old context policy never authorizes a new one.
        binding = nil;
    }
    if (!ks999_autoScrollNextHasEncoding(ks999_autoScrollNextItemClass,
            sel_registerName("cls"), NO, "#16@0:8")) return items;
    NSArray *components = nil;
    NSDictionary *services = nil;
    if (!ks999_autoScrollNextReadCollections(owner, moduleContext,
                                             &components, &services)) return items;
    NSUInteger inputTargets = 0;
    for (id item in (NSArray *)items) {
        Class cls = Nil;
        if (!ks999_autoScrollNextReadItemClass(item, &cls)) return items;
        if (ks999_autoScrollNextIsTargetClass(cls)) ++inputTargets;
    }
    BOOL foundTarget = ks999_autoScrollNextTargetInCollection(components) ||
        ks999_autoScrollNextTargetInCollection(services.allValues);
    if (!binding) {
        binding = [KS999AutoScrollNextAssemblyBinding new];
        binding.moduleContext = moduleContext;
    }
    KS999AutoScrollNextAssemblyContext *scope =
        objc_getAssociatedObject(moduleContext, &ks999_autoScrollNextAssemblyContextKey);
    if (!scope) scope = [KS999AutoScrollNextAssemblyContext new];
    KS999AutoScrollNextAssemblyPlan plan = ks999_autoScrollNextAssemblyPolicy(
        enabled, &binding->assembly, scope->pending, foundTarget, inputTargets);
    NSMutableArray *result = nil;
    NSUInteger index = 0, removed = 0;
    size_t seen = 0;
    for (id item in (NSArray *)items) {
        Class cls = Nil;
        if (!ks999_autoScrollNextReadItemClass(item, &cls)) return items;
        if (!ks999_autoScrollNextAssemblyKeepItem(
                &plan, ks999_autoScrollNextIsTargetClass(cls), &seen)) {
            if (!result) result = [items mutableCopy];
            [result removeObjectAtIndex:index - removed];
            ++removed;
        }
        ++index;
    }
    if (plan.appendTarget) {
        /* Proven native descriptor factory ABI @24@0:8#16. Passing an Item,
         * NOT a Class/module array, lets native policy decide whether to init.
         */
        id descriptor = ((id (*)(id, SEL, Class))objc_msgSend)(
            ks999_autoScrollNextItemClass, sel_registerName("itemWithClass:"),
            ks999_autoScrollNextModuleClass);
        Class cls = Nil;
        if (!ks999_autoScrollNextReadItemClass(descriptor, &cls) ||
            cls != ks999_autoScrollNextModuleClass) return items;
        if (!result) result = [items mutableCopy];
        [result addObject:descriptor];
    }
    /* Publish associations/out-parameters before the no-throw C reservation.
     * The native loop may reenter BEFORE components adopts at the method tail.
     * This call owns only its pending bit, not a native instance or Item flags.
     */
    objc_setAssociatedObject(owner, &ks999_autoScrollNextAssemblyBindingKey,
                             binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(moduleContext, &ks999_autoScrollNextAssemblyContextKey,
                             scope, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    *outBinding = binding;
    *outScope = scope;
    *ownsPending = ks999_autoScrollNextAssemblyBegin(
        &binding->assembly, &scope->pending, enabled, &plan);
    return result ?: items;
}

static void ks999_autoScrollNextSyncAdopted(id owner,
                                            KS999AutoScrollNextAssemblyBinding *binding) {
    @try {
        if (!binding || !NSThread.isMainThread) return;
        id factoryContext = nil, moduleContext = nil, nativeOwner = nil;
        if (!ks999_autoScrollNextReadObject(owner, "context", &factoryContext) ||
            !ks999_autoScrollNextReadObject(factoryContext, "moduleContext", &moduleContext) ||
            binding.moduleContext != moduleContext ||
            !ks999_autoScrollNextReadObject(moduleContext, "componentManager", &nativeOwner) ||
            nativeOwner != owner) return;
        id components = nil;
        if (!ks999_autoScrollNextReadObject(owner, "components", &components) ||
            ![components isKindOfClass:[NSArray class]]) return;
        /* Never configure a service-only target: it may belong to the previous
         * owner of this context. Only the current owner's adopted components
         * with this exact module context may enter the existing weak-manager
         * flag policy. That policy alone performs ON/OFF restore/cancel work.
         */
        for (id module in (NSArray *)components) {
            id targetContext = nil;
            if ([module isKindOfClass:ks999_autoScrollNextModuleClass] &&
                ks999_autoScrollNextReadObject(module, "context", &targetContext) &&
                targetContext == moduleContext)
                ks999_autoScrollNextSyncNativeModule(module, NO);
        }
    } @catch (__unused NSException *exception) {
        // Post-adoption enhancement failure does not change native completion.
    }
}

%group KS999AutoScrollNextEntry
%hook KS999KwaiAutoScrollNextComponentManager

- (void)loadComponents:(id)items {
    id nativeItems = items;
    KS999AutoScrollNextAssemblyBinding *binding = nil;
    KS999AutoScrollNextAssemblyContext *scope = nil;
    BOOL ownsPending = NO;
    @try {
        nativeItems = ks999_autoScrollNextPrepareComponents(self, items, &binding,
                                                            &scope, &ownsPending);
    } @catch (__unused NSException *exception) {
        ks999_autoScrollNextFinishAssembly(binding, scope, ownsPending);
        binding = nil;
        scope = nil;
        ownsPending = NO;
        nativeItems = items; // Only pre-orig preparation is fail-open.
    }
    @try {
        %orig(nativeItems); // Exactly once. Native init failures MUST propagate.
        ks999_autoScrollNextSyncAdopted(self, binding);
    } @finally {
        ks999_autoScrollNextFinishAssembly(binding, scope, ownsPending);
    }
}

%end

%hook KS999KwaiAutoSwitchNextModule

- (void)updateWithFeed:(id)feed loopCount:(long long)loopCount
              playTime:(double)playTime totalDuration:(double)totalDuration {
    ks999_autoScrollNextSyncNativeModule(self, NO);
    %orig(feed, loopCount, playTime, totalDuration);
}

- (BOOL)enableSwitchNextWithFeed:(id)feed {
    ks999_autoScrollNextSyncNativeModule(self, NO);
    return %orig(feed);
}

/* Every feed surface (home tab, discover, featured, detail) creates its own
 * module instance. The progress callback above is not delivered for every
 * surface, so the same per-manager policy is also applied on the native
 * playback-status and item-change boundaries. Only an enabled, valid manager
 * is ever written; OFF restores are untouched.
 */
- (void)videoPlayingStatusChanged:(BOOL)playing feed:(id)feed {
    ks999_autoScrollNextSyncNativeModule(self, NO);
    %orig;
}

- (void)ksgr_itemDidChange:(id)item {
    %orig;
    @try {
        ks999_autoScrollNextSyncNativeModule(self, YES);
    } @catch (__unused NSException *exception) {
        // Feed-ID probing/rearming is optional and never alters native results.
    }
}

- (void)observeStatusEvents {
    ks999_autoScrollNextSyncNativeModule(self, NO);
    %orig;
}

%end

/* This is deliberately only the native permission predicate. When our own
 * switch is ON the native normal-screen gate is granted; when OFF the exact
 * native result is returned. Subsequent eligibility and actual feed
 * navigation remain entirely in Kuaishou.
 */
%hook KS999AutoScrollNextNormalVideoPage
- (BOOL)enableAutoPlayNextInNormalScreen {
    if (ks999_isAutoScrollNextEnabled()) return YES;
    return %orig;
}
%end

%hook KS999AutoScrollNextAdVideoPage
- (BOOL)enableAutoPlayNextInNormalScreen {
    if (ks999_isAutoScrollNextEnabled()) return YES;
    return %orig;
}
%end

%hook KS999AutoScrollNextAdPredictActor
- (BOOL)enableAutoPlayNextInNormalScreen {
    if (ks999_isAutoScrollNextEnabled()) return YES;
    return %orig;
}
%end
%end

static BOOL ks999_installAutoScrollNextMethodGate(Class componentManagerClass,
                                                 Class moduleClass,
                                                 Class normalVideoClass,
                                                 Class adVideoClass,
                                                 Class adPredictActorClass) {
    if (!componentManagerClass || !moduleClass || !normalVideoClass || !adVideoClass ||
        !adPredictActorClass || !ks999_autoScrollNextTipsClass ||
        !ks999_autoScrollNextControllerClass || !ks999_autoScrollNextItemClass) return NO;
    KS999AutoScrollNextInterface *moduleInterface =
        ks999_autoScrollNextModuleInterface(moduleClass);
    KS999AutoScrollNextInterface *managerInterface =
        ks999_autoScrollNextManagerInterface(ks999_autoScrollNextTipsClass);
    return moduleInterface && moduleInterface->valid &&
           managerInterface && managerInterface->valid &&
           ks999_autoScrollNextHasEncoding(componentManagerClass,
               sel_registerName("loadComponents:"), NO, "v24@0:8@16") &&
           ks999_autoScrollNextHasEncoding(ks999_autoScrollNextItemClass,
               sel_registerName("itemWithClass:"), YES, "@24@0:8#16") &&
           ks999_autoScrollNextHasEncoding(moduleClass,
               sel_registerName("initWithComponentInitiateContext:"), NO, "@24@0:8@16") &&
           ks999_autoScrollNextHasEncoding(moduleClass,
               sel_registerName("updateWithFeed:loopCount:playTime:totalDuration:"),
               NO, "v48@0:8@16q24d32d40") &&
           ks999_autoScrollNextHasEncoding(moduleClass,
               sel_registerName("enableSwitchNextWithFeed:"), NO, "B24@0:8@16") &&
           ks999_autoScrollNextHasEncoding(normalVideoClass,
               sel_registerName("enableAutoPlayNextInNormalScreen"), NO, "B16@0:8") &&
           ks999_autoScrollNextHasEncoding(adVideoClass,
               sel_registerName("enableAutoPlayNextInNormalScreen"), NO, "B16@0:8") &&
           ks999_autoScrollNextHasEncoding(adPredictActorClass,
               sel_registerName("enableAutoPlayNextInNormalScreen"), NO, "B16@0:8");
}

BOOL ks999_installAutoScrollNextHooks(void) {
    static BOOL installed;
    if (installed) return YES;
    @try {
        Class componentManagerClass = objc_lookUpClass("KSGRComponentManager");
        Class moduleClass = objc_lookUpClass("KSGRKwaiAutoSwitchNextModule");
        Class normalVideoClass = objc_lookUpClass("KSTabBarNewSlideFeedViewController");
        Class adVideoClass = objc_lookUpClass("KSAdTabBarFeedViewController");
        Class adPredictActorClass = objc_lookUpClass("KSAdPredictToNextActor");
        ks999_autoScrollNextControllerClass = objc_lookUpClass("KSGRKwaiController");
        ks999_autoScrollNextItemClass = objc_lookUpClass("KSGrootComponentItem");
        ks999_autoScrollNextTipsClass = objc_lookUpClass("KSGRKwaiAutoSwitchNextTipsManager");
        if (!ks999_installAutoScrollNextMethodGate(componentManagerClass, moduleClass,
                normalVideoClass, adVideoClass, adPredictActorClass)) return NO;
        ks999_autoScrollNextComponentManagerClass = componentManagerClass;
        ks999_autoScrollNextModuleClass = moduleClass;
        %init(KS999AutoScrollNextEntry,
              KS999KwaiAutoScrollNextComponentManager = componentManagerClass,
              KS999KwaiAutoSwitchNextModule = moduleClass,
              KS999AutoScrollNextNormalVideoPage = normalVideoClass,
              KS999AutoScrollNextAdVideoPage = adVideoClass,
              KS999AutoScrollNextAdPredictActor = adPredictActorClass);
        installed = YES;
        return YES; // Registration only; native gates and lifecycle stay authoritative.
    } @catch (__unused NSException *exception) {
        return NO;
    }
}
