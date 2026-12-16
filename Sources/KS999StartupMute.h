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
    BOOL userIntent;
    BOOL ambiguous;
    BOOL active;
} KS999StartupMuteInitScope;
void ks999_startupMuteBeginInitialization(KS999StartupMuteInitScope *scope, id manager);
// Must be called once from @finally; preserves the native init-family result.
void ks999_startupMuteEndInitialization(KS999StartupMuteInitScope *scope,
                                        id manager, BOOL completed);
// Mark an observed, verified user-input source before its native handler runs.
// This only changes the process-local startup policy and active init scope; it
// never writes native mute, player, or system-volume state. The marker is
// intentionally shared by hardware-volume and icon-event hooks.
void ks999_startupMuteNoteUserIntent(void);
// Resolve a native manual argument. Only the first matching YES in a
// main-thread, outermost, unambiguous initialization scope with no user-intent
// marker may be normalized.
BOOL ks999_startupMuteManualArgument(id manager, BOOL manual);
#ifdef __cplusplus
}
#endif
