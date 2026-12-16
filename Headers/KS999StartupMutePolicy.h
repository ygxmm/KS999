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

/* A native manual-open request permanently gives the policy back to native. */
static inline void ks999_startupMuteManualOpen(KS999StartupMutePolicy *s) {
    if (!s) return;
    s->manual = true;
    s->armed = false;
}

/*
 * Forward only the first, proven automatic YES as native NO.  The proof is
 * supplied by the runtime; this policy deliberately does not inspect scopes,
 * receivers, threads, or copied object state.
 */
static inline bool ks999_startupMuteForwardManual(KS999StartupMutePolicy *s,
                                                  bool currentlyEnabled,
                                                  bool trustedInternalAutoOpen) {
    if (!s) return true;
    if (trustedInternalAutoOpen) {
        if (s->initialized && s->armed && !s->consumed && !s->manual &&
            currentlyEnabled) {
            return false;
        }
        /* A trusted-but-ineligible call is native behavior, not takeover. */
        return true;
    }
    /* The caller invokes this function only for the original manual=YES. */
    ks999_startupMuteManualOpen(s);
    return true;
}

/* Consume the first eligible native-init decision, including no-write cases.
 * true authorizes one native mute write, never a system-volume change.
 * A native manual flag is always a conservative takeover, never an exemption.
 */
static inline bool ks999_startupMuteClaim(KS999StartupMutePolicy *s,
                                         bool currentlyEnabled,
                                         bool nativeManualOpen,
                                         bool nativeMuted) {
    if (!s || !s->initialized || !s->armed || s->consumed || s->manual) return false;
    s->consumed = true;
    s->armed = false;
    if (nativeManualOpen) {
        s->manual = true;
        return false;
    }
    return currentlyEnabled && !nativeMuted;
}

#endif /* KS999_STARTUP_MUTE_POLICY_H */
