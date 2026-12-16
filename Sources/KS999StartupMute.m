#import "KS999StartupMute.h"
#import "KS999Config.h"
#include "KS999StartupMutePolicy.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>
#import <mach-o/dyld.h>
#import <stdint.h>

// One process, one startup decision. No timers, playback loop, or persistent latch.
static KS999StartupMutePolicy ks999_startupMuteState;
static __thread KS999StartupMuteInitScope *ks999_startupMuteInitScopes;

static NSObject *ks999_startupMuteLock(void) {
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    return lock;
}

void ks999_prepareStartupMute(void) {
    @synchronized (ks999_startupMuteLock()) {
        ks999_startupMuteInitialize(&ks999_startupMuteState, ks999_isStartupMuteEnabled());
    }
}

static BOOL ks999_isVerifiedAutomaticInitCaller(const void *caller) {
    NSBundle *bundle = NSBundle.mainBundle;
    if (![bundle.bundleIdentifier isEqualToString:@"com.jiangjia.gif"] ||
        ![bundle objectForInfoDictionaryKey:@"CFBundleVersion"] ||
        ![[bundle objectForInfoDictionaryKey:@"CFBundleVersion"] isEqualToString:@"10118"] ||
        !caller) return NO;
    const struct mach_header *mainHeader = _dyld_get_image_header(0);
    if (!mainHeader) return NO;
    const uintptr_t pc = (uintptr_t)caller;
    const uintptr_t base = (uintptr_t)mainHeader;
    // Read-only capture on 14.11.10 (10118) proved the automatic init callsite.
    return pc >= base && pc - base == (uintptr_t)0x0c95ac38;
}

BOOL ks999_startupMuteManualArgument(id manager, BOOL manual,
                                     const void *nativeCaller) {
    if (!manual) return NO;
    KS999StartupMuteInitScope *scope = ks999_startupMuteInitScopes;
    const BOOL trustedInternalAutoOpen = NSThread.isMainThread && scope && scope->active &&
        !scope->ambiguous && !scope->observedManualOpen && manager &&
        scope->receiver == (__bridge void *)manager &&
        ks999_isVerifiedAutomaticInitCaller(nativeCaller);
    @synchronized (ks999_startupMuteLock()) {
        KS999StartupMutePolicy *state = &ks999_startupMuteState;
        // Consume the one proof before forwarding; no generic init-scope waiver.
        const BOOL forwarded = ks999_startupMuteForwardManual(
            state, ks999_isStartupMuteEnabled(), trustedInternalAutoOpen);
        if (trustedInternalAutoOpen && !forwarded) scope->observedManualOpen = YES;
        return forwarded;
    }
}

static BOOL ks999_startupMuteReceiver(id manager) {
    Class cls = objc_lookUpClass("KSSlideMuteManager");
    if (!cls || !manager || ![manager isKindOfClass:cls]) return NO;
    const char *names[] = {"munualOpen", "shouldMute", "setShouldMute:", "setMunualOpen:reason:"};
    const char *types[] = {"B16@0:8", "B16@0:8", "v20@0:8B16", "v28@0:8B16@20"};
    for (NSUInteger i = 0; i < 4; ++i) {
        Method method = class_getInstanceMethod(cls, sel_registerName(names[i]));
        const char *encoding = method ? method_getTypeEncoding(method) : NULL;
        if (!encoding || strcmp(encoding, types[i])) return NO;
    }
    return YES;
}

static void ks999_finishStartupMuteInitialization(id manager) {
    @synchronized (ks999_startupMuteLock()) {
        KS999StartupMutePolicy *state = &ks999_startupMuteState;
        if (!state->initialized || !state->armed || state->consumed || state->manual) return;
        @try {
            // Uncertain identity/thread/ABI consumes rather than deferring this
            // sole startup opportunity to a later object or playback event.
            if (!NSThread.isMainThread || !ks999_isStartupMuteEnabled() ||
                !ks999_startupMuteReceiver(manager)) {
                ks999_startupMuteClaim(state, false, false, false);
                return;
            }
            BOOL (*read)(id, SEL) = (BOOL (*)(id, SEL))objc_msgSend;
            const BOOL nativeManual = read(manager, sel_registerName("munualOpen"));
            const BOOL nativeMuted = read(manager, sel_registerName("shouldMute"));
            if (!ks999_startupMuteClaim(state, ks999_isStartupMuteEnabled(),
                                        nativeManual, nativeMuted)) return;
            // Normalization happened at the proven setter call site. A native
            // manual bit that remains true is therefore a real takeover.
            const BOOL finalManual = read(manager, sel_registerName("munualOpen"));
            if (state->manual) return;
            if (finalManual) {
                ks999_startupMuteManualOpen(state);
                return;
            }
            if (!ks999_isStartupMuteEnabled() || state->manual) return;
            ((void (*)(id, SEL, BOOL))objc_msgSend)(manager, sel_registerName("setShouldMute:"), YES);
        } @catch (__unused NSException *exception) {
            // Native access/write failure is not success and is never retried.
            ks999_startupMuteClaim(state, false, false, false);
        }
    }
}

void ks999_startupMuteBeginInitialization(KS999StartupMuteInitScope *scope, id manager) {
    if (!scope) return;
    KS999StartupMuteInitScope *previous = ks999_startupMuteInitScopes;
    for (KS999StartupMuteInitScope *active = previous; active; active = active->previous)
        active->ambiguous = YES;
    scope->previous = previous;
    scope->receiver = manager ? (__bridge void *)manager : NULL;
    scope->observedManualOpen = NO;
    scope->ambiguous = previous != NULL;
    scope->active = YES;
    ks999_startupMuteInitScopes = scope;
}

void ks999_startupMuteEndInitialization(KS999StartupMuteInitScope *scope,
                                        id manager, BOOL completed) {
    if (!scope || !scope->active) return;
    const BOOL isTop = ks999_startupMuteInitScopes == scope;
    const BOOL outermost = isTop && scope->previous == NULL;
    const BOOL unambiguous = !scope->ambiguous;
    const BOOL sameReceiver = isTop && manager &&
        scope->receiver == (__bridge void *)manager;
    if (isTop) {
        ks999_startupMuteInitScopes = scope->previous;
    } else {
        // Defensive unlink for malformed unwind order; never trust this frame.
        KS999StartupMuteInitScope **link = &ks999_startupMuteInitScopes;
        while (*link && *link != scope) link = &(*link)->previous;
        if (*link == scope) *link = scope->previous;
    }
    scope->active = NO;
    scope->ambiguous = YES;
    scope->observedManualOpen = NO;
    scope->receiver = NULL;
    scope->previous = NULL;
    if (!isTop) return;
    if (!outermost) return;
    if (!completed || !sameReceiver || !unambiguous || !manager) {
        @synchronized (ks999_startupMuteLock()) {
            ks999_startupMuteClaim(&ks999_startupMuteState, false, false, false);
        }
        return;
    }
    ks999_finishStartupMuteInitialization(manager);
}
