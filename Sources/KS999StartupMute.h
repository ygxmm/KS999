#pragma once
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
// Optional startup-only capability. It never gates the existing installers.
BOOL ks999_installStartupMuteHooks(void);
// Freeze this process's launch preference before any native mute manager init.
void ks999_prepareStartupMute(void);
// The init hook's stack frame is the sole proof scope. Its receiver pointer is
// identity-only and never retained; nested frames invalidate the outer proof.
typedef struct KS999StartupMuteInitScope {
    struct KS999StartupMuteInitScope *previous;
    void *receiver;
    BOOL observedManualOpen;
    BOOL ambiguous;
    BOOL active;
} KS999StartupMuteInitScope;
void ks999_startupMuteBeginInitialization(KS999StartupMuteInitScope *scope, id manager);
// Must be called once from @finally; preserves the native init-family result.
void ks999_startupMuteEndInitialization(KS999StartupMuteInitScope *scope,
                                        id manager, BOOL completed);
// Resolve the native argument; only the proven first automatic init-open may
// become NO. All other YES requests preserve native dispatch and user ownership.
BOOL ks999_startupMuteManualArgument(id manager, BOOL manual,
                                      const void *nativeCaller);
#ifdef __cplusplus
}
#endif
