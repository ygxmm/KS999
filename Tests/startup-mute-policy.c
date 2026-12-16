#include "KS999StartupMutePolicy.h"

#include <stdio.h>

static unsigned long checks;
static unsigned long writes;

#define CHECK(condition)                                                        \
    do {                                                                        \
        if (!(condition)) {                                                     \
            fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #condition); \
            return 1;                                                           \
        }                                                                       \
        ++checks;                                                               \
    } while (0)

static int checkState(const KS999StartupMutePolicy *s,
                      bool initialized, bool armed, bool consumed, bool manual) {
    CHECK(s != 0);
    CHECK(s->initialized == initialized);
    CHECK(s->armed == armed);
    CHECK(s->consumed == consumed);
    CHECK(s->manual == manual);
    return 0;
}

/* The production function authorizes the sole native write; this test counts it. */
static bool applyClaim(KS999StartupMutePolicy *s, bool currentlyEnabled,
                       bool nativeManualOpen, bool nativeMuted) {
    const bool shouldMute = ks999_startupMuteClaim(
        s, currentlyEnabled, nativeManualOpen, nativeMuted);
    if (shouldMute) ++writes;
    return shouldMute;
}

static int testNullSafety(void) {
    KS999StartupMutePolicy *nullState = 0;
    ks999_startupMuteInitialize(nullState, true);
    ks999_startupMuteManualOpen(nullState);
    CHECK(!ks999_startupMuteClaim(nullState, true, false, false));
    return 0;
}

static int testOffThenEnabled(void) {
    KS999StartupMutePolicy s = {false, false, false, false};
    writes = 0;
    ks999_startupMuteInitialize(&s, false);
    if (checkState(&s, true, false, false, false)) return 1;

    /* Launch OFF has no decision ticket; a later ON cannot create one. */
    CHECK(!applyClaim(&s, false, false, false));
    CHECK(!applyClaim(&s, true, false, false));
    CHECK(writes == 0);
    return checkState(&s, true, false, false, false);
}

static int testOnThenOff(void) {
    KS999StartupMutePolicy s = {false, false, false, false};
    writes = 0;
    ks999_startupMuteInitialize(&s, true);

    /* Launch ON but native init observes OFF: consume the ticket without writing. */
    CHECK(!applyClaim(&s, false, false, false));
    CHECK(!applyClaim(&s, true, false, false));
    CHECK(writes == 0);
    return checkState(&s, true, false, true, false);
}

static int testSuccessfulClaimAndRepeat(void) {
    KS999StartupMutePolicy s = {false, false, false, false};
    writes = 0;
    ks999_startupMuteInitialize(&s, true);
    CHECK(applyClaim(&s, true, false, false));
    CHECK(!applyClaim(&s, false, false, false));
    CHECK(writes == 1);
    return checkState(&s, true, false, true, false);
}

static int testNativeAlreadyMutedNoSecondWrite(void) {
    KS999StartupMutePolicy s = {false, false, false, false};
    writes = 0;
    ks999_startupMuteInitialize(&s, true);

    /* The native mute is already true: no redundant write is authorized. */
    CHECK(!applyClaim(&s, true, false, true));
    CHECK(!applyClaim(&s, true, false, false));
    CHECK(writes == 0);
    return checkState(&s, true, false, true, false);
}

static int testManualBeforeAndAfterInitialize(void) {
    KS999StartupMutePolicy before = {false, false, false, false};
    writes = 0;
    ks999_startupMuteManualOpen(&before);
    if (checkState(&before, false, false, false, true)) return 1;

    /* initialize must preserve the pre-init takeover; it may not force a write. */
    ks999_startupMuteInitialize(&before, true);
    CHECK(before.initialized);
    CHECK(before.manual);
    CHECK(!applyClaim(&before, true, false, false));
    CHECK(writes == 0);
    CHECK(before.manual);

    KS999StartupMutePolicy after = {false, false, false, false};
    ks999_startupMuteInitialize(&after, true);
    ks999_startupMuteManualOpen(&after);
    CHECK(!applyClaim(&after, true, false, false));
    CHECK(!applyClaim(&after, true, false, false));
    CHECK(writes == 0);
    return checkState(&after, true, false, false, true);
}

static int testInitializeOnlyOnce(void) {
    KS999StartupMutePolicy s = {false, false, false, false};
    writes = 0;
    ks999_startupMuteInitialize(&s, true);
    CHECK(!applyClaim(&s, false, false, false));
    CHECK(s.consumed);

    /* Negative regression: a second initialize must not re-arm or unconsume. */
    ks999_startupMuteInitialize(&s, true);
    CHECK(!applyClaim(&s, true, false, false));
    CHECK(writes == 0);
    if (checkState(&s, true, false, true, false)) return 1;

    KS999StartupMutePolicy preManual = {false, false, false, false};
    ks999_startupMuteManualOpen(&preManual);
    ks999_startupMuteInitialize(&preManual, true);
    ks999_startupMuteInitialize(&preManual, false);
    CHECK(!applyClaim(&preManual, true, false, false));
    return 0;
}

static int testNativeManualAtClaim(void) {
    KS999StartupMutePolicy s = {false, false, false, false};
    writes = 0;
    ks999_startupMuteInitialize(&s, true);
    CHECK(!applyClaim(&s, true, true, false));
    CHECK(s.manual);
    CHECK(!applyClaim(&s, true, false, false));
    CHECK(writes == 0);
    return checkState(&s, true, false, true, true);
}

typedef struct {
    unsigned op;
    bool launchOrEnabled;
    bool nativeManualOpen;
    bool nativeMuted;
} Event;

typedef struct {
    bool initialized;
    bool armed;
    bool consumed;
    bool manual;
} Shadow;

static unsigned nextRandom(unsigned *seed) {
    *seed = *seed * 1664525u + 1013904223u;
    return *seed;
}

static int compareState(const KS999StartupMutePolicy *actual, const Shadow *expected) {
    return checkState(actual, expected->initialized, expected->armed,
                      expected->consumed, expected->manual);
}

static int runEvent(KS999StartupMutePolicy *actual, Shadow *expected, Event event) {
    if (event.op == 0) {
        ks999_startupMuteInitialize(actual, event.launchOrEnabled);
        if (!expected->initialized) {
            expected->initialized = true;
            expected->armed = event.launchOrEnabled;
            expected->consumed = false;
        }
    } else if (event.op == 1) {
        ks999_startupMuteManualOpen(actual);
        expected->manual = true;
        expected->armed = false;
    } else {
        const bool eligible = expected->initialized && expected->armed &&
                              !expected->consumed && !expected->manual;
        const bool expectedDecision = eligible && event.launchOrEnabled &&
                                      !event.nativeManualOpen && !event.nativeMuted;
        const bool actualDecision = applyClaim(actual, event.launchOrEnabled,
                                               event.nativeManualOpen,
                                               event.nativeMuted);
        CHECK(actualDecision == expectedDecision);
        if (eligible) {
            expected->consumed = true;
            expected->armed = false;
            if (event.nativeManualOpen) expected->manual = true;
        }
    }
    return compareState(actual, expected);
}

static int testNativeRandomEventSequences(void) {
    static const Event prelude[] = {
        {2, true, false, false},  /* claim before init: no effect */
        {0, true, false, false},  /* one launch initialization */
        {2, false, false, false}, /* consume without a write */
        {0, true, false, false},  /* must not re-arm */
        {2, true, false, false},  /* catches double initialize */
        {1, false, false, false}, /* native manual takeover */
        {0, false, false, false}, /* later init must not force */
        {2, true, true, true}     /* no write after takeover */
    };

    for (unsigned sequence = 0; sequence != 32; ++sequence) {
        KS999StartupMutePolicy actual = {false, false, false, false};
        Shadow expected = {false, false, false, false};
        writes = 0;
        for (unsigned i = 0; i != sizeof(prelude) / sizeof(prelude[0]); ++i) {
            if (runEvent(&actual, &expected, prelude[i])) return 1;
        }
        CHECK(writes == 0);

        unsigned seed = 0x9e3779b9u ^ (sequence * 0x45d9f3bu);
        for (unsigned i = 0; i != 128; ++i) {
            const unsigned r = nextRandom(&seed);
            const Event event = {
                r % 3u,
                (nextRandom(&seed) & 1u) != 0,
                (nextRandom(&seed) & 1u) != 0,
                (nextRandom(&seed) & 1u) != 0
            };
            if (runEvent(&actual, &expected, event)) return 1;
        }
        CHECK(writes == 0);
        CHECK(actual.manual);
        CHECK(!actual.armed);
        CHECK(actual.consumed);
    }
    return 0;
}

static int testAllBinaryCombinations(void) {
    for (unsigned launch = 0; launch != 2; ++launch) {
        for (unsigned current = 0; current != 2; ++current) {
            for (unsigned nativeManual = 0; nativeManual != 2; ++nativeManual) {
                for (unsigned nativeMuted = 0; nativeMuted != 2; ++nativeMuted) {
                    KS999StartupMutePolicy s = {false, false, false, false};
                    writes = 0;
                    ks999_startupMuteInitialize(&s, launch != 0);
                    const bool expected = launch != 0 && current != 0 &&
                                          nativeManual == 0 && nativeMuted == 0;
                    CHECK(applyClaim(&s, current != 0, nativeManual != 0,
                                     nativeMuted != 0) == expected);
                    CHECK(writes == (expected ? 1u : 0u));
                    CHECK(s.initialized);
                    CHECK(!s.armed);
                    CHECK(s.consumed == (launch != 0));
                    CHECK(s.manual == (launch != 0 && nativeManual != 0));
                    CHECK(!applyClaim(&s, true, false, false));
                    CHECK(writes == (expected ? 1u : 0u));
                }
            }
        }
    }
    return 0;
}

/* Focused native boundary model: only a false->true manual transition unmutes.
 * It exercises production policy calls, not Objective-C dispatch or full native init.
 */
typedef struct {
    bool manual;
    bool muted;
    unsigned calls;
    unsigned noCalls;
    unsigned unmuteTransitions;
    unsigned sameYesCalls;
} NativeBoundary;

static void simulateNativeManual(NativeBoundary *native, bool manual) {
    ++native->calls;
    if (!manual) ++native->noCalls;
    if (manual && !native->manual) {
        native->muted = false;
        ++native->unmuteTransitions;
    } else if (manual) {
        ++native->sameYesCalls;
    }
    native->manual = manual;
}

static int testForwardManualNativeInitThenUser(void) {
    KS999StartupMutePolicy s = {false, false, false, false};
    NativeBoundary native = {false, true, 0, 0, 0, 0};
    writes = 0;
    ks999_startupMuteInitialize(&s, true);

    /* The first proven automatic YES is dispatched once to native as NO. */
    const bool automatic = ks999_startupMuteForwardManual(&s, true, true);
    CHECK(!automatic);
    if (checkState(&s, true, true, false, false)) return 1;
    simulateNativeManual(&native, automatic);
    CHECK(native.calls == 1);
    CHECK(native.noCalls == 1);
    CHECK(native.muted && !native.manual);
    CHECK(native.unmuteTransitions == 0);

    /* Native init already left mute=YES: consume with zero extra setMute:YES. */
    CHECK(!applyClaim(&s, true, native.manual, native.muted));
    CHECK(writes == 0);
    if (checkState(&s, true, false, true, false)) return 1;
    CHECK(!applyClaim(&s, true, false, false));
    CHECK(writes == 0);

    /* A real later YES must remain YES and must not hit native's same-YES path. */
    const bool user = ks999_startupMuteForwardManual(&s, true, false);
    CHECK(user);
    simulateNativeManual(&native, user);
    CHECK(native.calls == 2);
    CHECK(native.manual && !native.muted);
    CHECK(native.unmuteTransitions == 1);
    CHECK(native.sameYesCalls == 0);
    if (checkState(&s, true, false, true, true)) return 1;
    CHECK(!applyClaim(&s, true, false, false));
    CHECK(writes == 0);
    return 0;
}

static int testForwardManualTakeoverBeforeClaim(void) {
    KS999StartupMutePolicy s = {false, false, false, false};
    writes = 0;
    ks999_startupMuteInitialize(&s, true);
    CHECK(!ks999_startupMuteForwardManual(&s, true, true));
    if (checkState(&s, true, true, false, false)) return 1;
    /* The runtime spends the scope proof; repeated automatic YES is untrusted. */
    CHECK(ks999_startupMuteForwardManual(&s, true, false));
    if (checkState(&s, true, false, false, true)) return 1;
    CHECK(ks999_startupMuteForwardManual(&s, true, true));
    CHECK(!applyClaim(&s, true, false, false));
    CHECK(writes == 0);
    return checkState(&s, true, false, false, true);
}

static int testOldManualExemptionCannotRestoreUserOpen(void) {
    NativeBoundary native = {false, true, 0, 0, 0, 0};
    /* Rejected old path: leave automatic native manual=YES, then remute. */
    simulateNativeManual(&native, true);
    CHECK(native.manual && !native.muted);
    CHECK(native.unmuteTransitions == 1);
    native.muted = true; /* old post-init setMute:YES, not a production write */
    simulateNativeManual(&native, true);
    CHECK(native.manual && native.muted);
    CHECK(native.sameYesCalls == 1);
    CHECK(native.unmuteTransitions == 1);
    /* The positive production test above must instead take false->true. */
    return 0;
}

/* Minimal dispatch state for the source-marker contract. The runtime tests
 * separately bind these transitions to the actual Objective-C entry points. */
typedef struct {
    bool active;
    bool userIntent;
    bool observedManualOpen;
} TestInitScope;

typedef enum {
    TestUserVolumeInput,
    TestUserIconInput
} TestUserInput;

static void simulateVerifiedUserIntent(KS999StartupMutePolicy *s,
                                       TestInitScope *scope,
                                       TestUserInput input) {
    (void)input; /* Both verified entry points share the production note helper. */
    if (scope && scope->active) scope->userIntent = true;
    ks999_startupMuteManualOpen(s);
}

static int testAutomaticInitThenVolumeOrIconUserTakesOver(void) {
    for (unsigned input = TestUserVolumeInput; input <= TestUserIconInput; ++input) {
        KS999StartupMutePolicy s = {false, false, false, false};
        NativeBoundary native = {false, false, 0, 0, 0, 0};
        TestInitScope scope = {true, false, false};
        writes = 0;
        ks999_startupMuteInitialize(&s, true);

        /* The one trusted initialization YES is sent to native as NO. */
        const bool automatic = ks999_startupMuteForwardManual(&s, true, true);
        CHECK(!automatic);
        scope.observedManualOpen = true;
        simulateNativeManual(&native, automatic);
        CHECK(native.noCalls == 1 && !native.manual && !native.muted);

        /* Init completion claims exactly one mute write before user input. */
        CHECK(applyClaim(&s, true, native.manual, native.muted));
        CHECK(writes == 1);
        native.muted = true; /* The authorized setShouldMute:YES write. */
        CHECK(!native.manual && native.muted);

        /* Physical volume movement and the user icon event both use this path. */
        simulateVerifiedUserIntent(&s, &scope, (TestUserInput)input);
        CHECK(scope.userIntent);
        CHECK(s.manual && !s.armed);
        const bool userYes = ks999_startupMuteForwardManual(&s, true, false);
        CHECK(userYes);
        simulateNativeManual(&native, userYes);
        CHECK(native.manual && !native.muted);
        CHECK(native.unmuteTransitions == 1);
        CHECK(native.sameYesCalls == 0);
        CHECK(!applyClaim(&s, true, native.manual, native.muted));
        CHECK(writes == 1);
        CHECK(s.consumed && s.manual && !s.armed);
    }
    return 0;
}

static int testUserInputBeforeAutomaticYesIsNotSuppressedOrRemuted(void) {
    for (unsigned input = TestUserVolumeInput; input <= TestUserIconInput; ++input) {
        KS999StartupMutePolicy s = {false, false, false, false};
        NativeBoundary native = {false, true, 0, 0, 0, 0};
        TestInitScope scope = {true, false, false};
        writes = 0;
        ks999_startupMuteInitialize(&s, true);

        /* A user event arrives inside init before native's automatic YES. */
        simulateVerifiedUserIntent(&s, &scope, (TestUserInput)input);
        CHECK(scope.userIntent && s.manual && !s.armed);
        const bool userYes = ks999_startupMuteForwardManual(&s, true, false);
        CHECK(userYes); /* User's setter reaches native unchanged. */
        simulateNativeManual(&native, userYes);
        CHECK(native.manual && !native.muted);
        CHECK(native.unmuteTransitions == 1);

        /* userIntent makes the later init YES ineligible for normalization. */
        const bool trustedAutomatic = !scope.userIntent && !scope.observedManualOpen;
        CHECK(!trustedAutomatic);
        const bool laterAutomatic = ks999_startupMuteForwardManual(
            &s, true, trustedAutomatic);
        CHECK(laterAutomatic);
        simulateNativeManual(&native, laterAutomatic);
        CHECK(native.manual && !native.muted);
        CHECK(native.sameYesCalls == 1);

        /* Finish must not reclaim/consume the ticket or issue a remute. */
        CHECK(!applyClaim(&s, true, native.manual, native.muted));
        CHECK(writes == 0);
        CHECK(s.manual && !s.armed && !s.consumed);
        CHECK(native.unmuteTransitions == 1 && !native.muted);
    }
    return 0;
}

static int testNoUserIntentKeepsStartupMute(void) {
    KS999StartupMutePolicy s = {false, false, false, false};
    NativeBoundary native = {false, false, 0, 0, 0, 0};
    TestInitScope scope = {true, false, false};
    writes = 0;
    ks999_startupMuteInitialize(&s, true);

    const bool automatic = ks999_startupMuteForwardManual(&s, true, true);
    CHECK(!automatic);
    scope.observedManualOpen = true;
    simulateNativeManual(&native, automatic);
    CHECK(!native.manual && !native.muted);
    CHECK(applyClaim(&s, true, native.manual, native.muted));
    native.muted = true; /* One native setShouldMute:YES; no system-volume mutation. */
    CHECK(writes == 1);
    CHECK(native.muted && !native.manual);
    CHECK(!scope.userIntent);
    CHECK(s.consumed && !s.armed && !s.manual);
    CHECK(!applyClaim(&s, true, native.manual, native.muted));
    CHECK(writes == 1);
    return 0;
}

int main(void) {
    if (testNullSafety()) return 1;
    if (testOffThenEnabled()) return 1;
    if (testOnThenOff()) return 1;
    if (testSuccessfulClaimAndRepeat()) return 1;
    if (testNativeAlreadyMutedNoSecondWrite()) return 1;
    if (testManualBeforeAndAfterInitialize()) return 1;
    if (testInitializeOnlyOnce()) return 1;
    if (testNativeManualAtClaim()) return 1;
    if (testNativeRandomEventSequences()) return 1;
    if (testAllBinaryCombinations()) return 1;
    if (testForwardManualNativeInitThenUser()) return 1;
    if (testForwardManualTakeoverBeforeClaim()) return 1;
    if (testOldManualExemptionCannotRestoreUserOpen()) return 1;
    if (testAutomaticInitThenVolumeOrIconUserTakesOver()) return 1;
    if (testUserInputBeforeAutomaticYesIsNotSuppressedOrRemuted()) return 1;
    if (testNoUserIntentKeepsStartupMute()) return 1;
    printf("startup mute policy C11/C++17 direct production-header tests: %lu checks: pass\n", checks);
    return 0;
}
