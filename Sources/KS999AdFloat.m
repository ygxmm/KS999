#import "KS999AdFloat.h"
#import "KS999Config.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <substrate.h>
#include <string.h>

// Main-thread-only leases; neither observations nor singleton owners are retained.
@interface KS999AdFloatLease : NSObject
@property(nonatomic, weak) id component;
@property(nonatomic, weak) id config;
@property(nonatomic, weak) UIView *pan;
@property(nonatomic, weak) UIView *parent;
@property(nonatomic, weak) UIView *child;
@property(nonatomic, weak) UIWindow *window;
@end
@implementation KS999AdFloatLease
@end
// The service owns exactly one current operating component and one pan.
static KS999AdFloatLease *ks999_adLease;
static __weak id ks999_adService, ks999_adManager;
static NSUInteger ks999_adDepth;
static BOOL ks999_adPending, ks999_adInstalled;
static id ks999_adObserver;
static void (*ks999_adShowOriginal)(id, SEL);
static void (*ks999_adUpdateOriginal)(id, SEL);
static void (*ks999_adHideOriginal)(id, SEL);
static void (*ks999_adSetOriginal)(id, SEL, id);

static BOOL ks999_adIs(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return object && cls && object_getClass(object) == cls;
}
static BOOL ks999_adABI(Method method, const char *encoding) {
    return method && strcmp(method_getTypeEncoding(method), encoding) == 0;
}
// Protocol-qualified id ivars are object slots too; blocks/scalars are not.
static BOOL ks999_adObjectSlotType(const char *type) {
    return type && type[0] == '@' && type[1] != '?';
}
// No lazy getters: validate the slot category, then the exact runtime instance class.
static id ks999_adSlot(id owner, const char *name, NSString *className) {
    if (!owner) return nil;
    Ivar slot = class_getInstanceVariable(object_getClass(owner), name);
    const char *type = slot ? ivar_getTypeEncoding(slot) : NULL;
    if (!ks999_adObjectSlotType(type)) return nil;
    id value = object_getIvar(owner, slot);
    return ks999_adIs(value, className) ? value : nil;
}
static id ks999_adSingleton(NSString *name) {
    Class cls = NSClassFromString(name);
    SEL selector = @selector(sharedInstance);
    if (!cls || !ks999_adABI(class_getClassMethod(cls, selector), "@16@0:8")) return nil;
    id value = ((id (*)(id, SEL))objc_msgSend)(cls, selector);
    return ks999_adIs(value, name) ? value : nil;
}
static UIView *ks999_adChild(id component, UIView *pan) {
    UIView *child = ks999_adSlot(pan, "_suspensionView", @"KSPendantSuspensionView");
    if (child && child.superview == pan &&
        ks999_adSlot(component, "_suspensionView", @"KSPendantSuspensionView") == child) return child;
    child = ks999_adSlot(pan, "_adsorptionView", @"KSPendantAdsorptionView");
    return child && child.superview == pan &&
        ks999_adSlot(component, "_adsorptionView", @"KSPendantAdsorptionView") == child ? child : nil;
}
static BOOL ks999_adBinding(id component, UIView *pan, id config, UIView *parent,
                            UIWindow *window, UIView *child) {
    return ks999_adIs(ks999_adService, @"KSPendantViewService") &&
        ks999_adIs(ks999_adManager, @"KSPendantScheduleManager") &&
        ks999_adSlot(ks999_adService, "_operatingComponent", @"KSPendantOperatingComponent") == component &&
        component && ks999_adSlot(component, "_pendantPanView", @"KSPendantPanView") == pan && pan &&
        config && ks999_adSlot(ks999_adManager, "_pendantConfig", @"KSPendantConfig") == config &&
        parent && pan.superview == parent && window && pan.window == window &&
        child && ks999_adChild(component, pan) == child;
}
static BOOL ks999_adLeaseMatches(KS999AdFloatLease *lease) {
    return lease && ks999_adBinding(lease.component, lease.pan, lease.config,
                                    lease.parent, lease.window, lease.child);
}
// Forget before any write; stale/foreign/reparented bindings never receive a replay.
static void ks999_adRelease(id component, BOOL restore) {
    KS999AdFloatLease *lease = ks999_adLease;
    if (!lease || (component && lease.component != component)) return;
    ks999_adLease = nil;
    if (!restore) return;
    ks999_adService = ks999_adSingleton(@"KSPendantViewService");
    ks999_adManager = ks999_adSingleton(@"KSPendantScheduleManager");
    UIView *pan = lease.pan;
    if (ks999_adLeaseMatches(lease) && pan.hidden) pan.hidden = NO;
}
// The sole hide commit. An already-hidden native view never gives us ownership.
static void ks999_adCommit(id component) {
    if (!ks999_isAdFloatHiddenEnabled()) return;
    UIView *pan = ks999_adSlot(component, "_pendantPanView", @"KSPendantPanView");
    id config = ks999_adSlot(ks999_adManager, "_pendantConfig", @"KSPendantConfig");
    UIView *parent = pan.superview, *child = ks999_adChild(component, pan);
    UIWindow *window = pan.window;
    if (!ks999_adBinding(component, pan, config, parent, window, child)) return;
    if (pan.hidden) return; // Includes the same lease: no redundant hidden writes.
    KS999AdFloatLease *lease = [KS999AdFloatLease new];
    lease.component = component; lease.pan = pan; lease.config = config;
    lease.parent = parent; lease.window = window; lease.child = child;
    if (!ks999_adLeaseMatches(lease) || !ks999_isAdFloatHiddenEnabled()) return;
    ks999_adLease = lease;
    pan.hidden = YES;
}
static void ks999_adReconcile(id component) {
    @try {
        if (!ks999_isAdFloatHiddenEnabled()) { ks999_adRelease(nil, YES); return; }
        // The documented accessors refer to the already-initialized native singletons.
        ks999_adService = ks999_adSingleton(@"KSPendantViewService");
        ks999_adManager = ks999_adSingleton(@"KSPendantScheduleManager");
        id current = ks999_adSlot(ks999_adService, "_operatingComponent", @"KSPendantOperatingComponent");
        // Evict stale ownership without touching its former physical resource.
        if (ks999_adLease && !ks999_adLeaseMatches(ks999_adLease)) ks999_adLease = nil;
        if (!component || current == component) ks999_adCommit(current);
    } @catch (__unused NSException *exception) {
        // Optional feature failures never change native control flow.
    }
}
void ks999_refreshAdFloat(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ ks999_refreshAdFloat(); });
        return; // Queue only a refresh, never a captured owner/binding.
    }
    if (!ks999_adInstalled) return;
    ks999_adPending = YES;
    if (ks999_adDepth) return;
    ks999_adDepth++;
    @try {
        for (unsigned pass = 0; pass < 2 && ks999_adPending; pass++) {
            ks999_adPending = NO;
            ks999_adReconcile(nil);
        }
    } @finally { ks999_adDepth--; }
}
// On first show the pan can be attached before either child exists. The native
// update builds both children. Re-read the current binding only after it returns.
static void ks999_adDisplay(id self, SEL command, void (*original)(id, SEL)) {
    BOOL main = NSThread.isMainThread;
    if (main) ks999_adDepth++;
    @try {
        original(self, command);
        if (main && ks999_adDepth == 1) ks999_adReconcile(self);
    } @finally {
        if (main) {
            ks999_adDepth--;
            if (!ks999_adDepth && ks999_adPending) ks999_refreshAdFloat();
        }
    }
}
static void ks999_adShow(id self, SEL command) {
    ks999_adDisplay(self, command, ks999_adShowOriginal);
}
static void ks999_adUpdate(id self, SEL command) {
    ks999_adDisplay(self, command, ks999_adUpdateOriginal);
}
static void ks999_adHide(id self, SEL command) {
    BOOL main = NSThread.isMainThread;
    if (main) ks999_adDepth++;
    @try { ks999_adHideOriginal(self, command); }
    @finally {
        if (main) {
            @try { ks999_adRelease(self, NO); }
            @catch (__unused NSException *exception) { }
            @finally {
                ks999_adDepth--;
                if (!ks999_adDepth && ks999_adPending) ks999_refreshAdFloat();
            }
        }
    }
}
static void ks999_adSet(id self, SEL command, id pan) {
    BOOL main = NSThread.isMainThread;
    if (main) ks999_adDepth++;
    @try {
        if (main) {
            @try { ks999_adRelease(self, YES); }
            @catch (__unused NSException *exception) { }
        }
        ks999_adSetOriginal(self, command, pan);
        if (main && ks999_adDepth == 1) ks999_adReconcile(self);
    } @finally {
        if (main) {
            ks999_adDepth--;
            if (!ks999_adDepth && ks999_adPending) ks999_refreshAdFloat();
        }
    }
}
BOOL ks999_installAdFloatHooks(void) {
    if (!NSThread.isMainThread) return NO;
    if (ks999_adInstalled) return YES;
    Class cls = NSClassFromString(@"KSPendantOperatingComponent");
    SEL show = @selector(showPendant), hide = @selector(hiddenPendant);
    SEL setter = @selector(setPendantPanView:), shared = @selector(sharedInstance);
    SEL update = sel_registerName("updatePendant");
    BOOL supportsUpdate = cls && ks999_adABI(class_getInstanceMethod(cls, update), "v16@0:8");
    // The original group remains available on versions without the new event.
    if (!cls || !ks999_adABI(class_getInstanceMethod(cls, show), "v16@0:8") ||
        !ks999_adABI(class_getInstanceMethod(cls, hide), "v16@0:8") ||
        !ks999_adABI(class_getInstanceMethod(cls, setter), "v24@0:8@16") ||
        !ks999_adABI(class_getClassMethod(NSClassFromString(@"KSPendantViewService"), shared), "@16@0:8") ||
        !ks999_adABI(class_getClassMethod(NSClassFromString(@"KSPendantScheduleManager"), shared), "@16@0:8")) return NO;
    MSHookMessageEx(cls, show, (IMP)ks999_adShow, (IMP *)&ks999_adShowOriginal);
    MSHookMessageEx(cls, hide, (IMP)ks999_adHide, (IMP *)&ks999_adHideOriginal);
    MSHookMessageEx(cls, setter, (IMP)ks999_adSet, (IMP *)&ks999_adSetOriginal);
    if (supportsUpdate)
        MSHookMessageEx(cls, update, (IMP)ks999_adUpdate, (IMP *)&ks999_adUpdateOriginal);
    ks999_adInstalled = YES;
    ks999_adObserver = [NSNotificationCenter.defaultCenter
        addObserverForName:KS999AdFloatPreferencesDidChangeNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            ks999_refreshAdFloat();
        }];
    if (ks999_isAdFloatHiddenEnabled()) ks999_refreshAdFloat();
    return YES;
}
