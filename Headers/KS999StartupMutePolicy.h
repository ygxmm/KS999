#ifndef KS999_STARTUP_MUTE_POLICY_H
#define KS999_STARTUP_MUTE_POLICY_H

#include <stdbool.h>

/* Process-local, zero-initialized state; the caller owns serialization. */
typedef struct {
    bool initialized;
    bool armed;
    bool consumed;
    bool manual;
} KS999StartupMutePolicy;

/* Capture the launch setting once. A pre-initialize manual takeover survives. */
static inline void ks999_startupMuteInitialize(KS999StartupMutePolicy *s,
                                              bool enabledAtLaunch) {
    if (!s || s->initialized) return;
    s->initialized = true;
    s->armed = enabledAtLaunch;
    s->consumed = false;
}

/* Native manualOpen:YES permanently takes ownership for this process. */
static inline void ks999_startupMuteManualOpen(KS999StartupMutePolicy *s) {
    if (!s) return;
    s->manual = true;
    s->armed = false;
}

/* Consume the first eligible native-init decision, including a no-write result.
 * true authorizes one native mute write, never a system-volume change.
 * An ineligible (or null) state is left untouched; nothing can rearm it.
 */
static inline bool ks999_startupMuteClaim(KS999StartupMutePolicy *s,
                                         bool currentlyEnabled,
                                         bool nativeManualOpen,
                                         bool nativeMuted) {
    if (!s || !s->initialized || !s->armed || s->consumed || s->manual) return false;
    s->consumed = true;
    s->armed = false;
    if (nativeManualOpen) s->manual = true;
    return currentlyEnabled && !nativeManualOpen && !nativeMuted;
}

#endif /* KS999_STARTUP_MUTE_POLICY_H */
