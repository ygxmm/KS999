#import "KS999StartupMute.h"
#import "KS999Config.h"
#include "KS999StartupMutePolicy.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>

// One process, one startup decision. No timers, playback loop, or persistent latch.
static KS999StartupMutePolicy ks999_startupMuteState;
static __thread NSUInteger ks999_startupMuteInitDepth;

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

void ks999_noteStartupMuteManualOpen(void) {
    // Also accepts a user action arriving before native init has finished.
    @synchronized (ks999_startupMuteLock()) {
        ks999_startupMuteManualOpen(&ks999_startupMuteState);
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
        // Uncertain results consume this opportunity; they never arm a later play.
        if (!NSThread.isMainThread || !ks999_isStartupMuteEnabled() || !ks999_startupMuteReceiver(manager)) {
            ks999_startupMuteClaim(state, false, false, false);
            return;
        }
        @try {
            BOOL (*read)(id, SEL) = (BOOL (*)(id, SEL))objc_msgSend;
            const BOOL manual = read(manager, sel_registerName("munualOpen"));
            const BOOL nativeMuted = read(manager, sel_registerName("shouldMute"));
            if (!ks999_startupMuteClaim(state, ks999_isStartupMuteEnabled(), manual, nativeMuted)) return;
            // Claim before dispatch: reentry, repeated init and future playback
            // cannot issue a second enhancement. Re-read manual intent last.
            if (state->manual || read(manager, sel_registerName("munualOpen"))) {
                ks999_startupMuteManualOpen(state);
                return;
            }
            if (!ks999_isStartupMuteEnabled()) return;
            ((void (*)(id, SEL, BOOL))objc_msgSend)(manager, sel_registerName("setShouldMute:"), YES);
        } @catch (__unused NSException *exception) {
            // Native failure is not success and is never retried by this process.
            ks999_startupMuteClaim(state, false, false, false);
        }
    }
}

void ks999_startupMuteBeginInitialization(void) {
    ks999_startupMuteInitDepth++;
}

void ks999_startupMuteEndInitialization(id manager, BOOL completed) {
    if (!ks999_startupMuteInitDepth) return;
    ks999_startupMuteInitDepth--;
    // Keep the Objective-C init-family result on its original method path.
    if (!ks999_startupMuteInitDepth && completed && manager)
        ks999_finishStartupMuteInitialization(manager);
}
