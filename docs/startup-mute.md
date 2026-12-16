# Startup mute initialization-source fix

Baseline: `main` at `abc693bf31fd97b1c7449fdeb15576aba21ef47a` (RootHide v46). The fix replaces the faulty source classification in the same production modules; it does not add a parallel Hook or change the accepted v44 comment-viewport behavior.

## Contract

- Setting title: `启动默认静音增强`; its single key is `com.ygxmm.ks999.startup_mute`.
- Missing preference reads `false`; viewing settings does not create a default. The selected launch value is frozen once per process. Toggling it affects the next cold launch, not the current process.
- If enabled, observe the existing `KSSlideMuteManager -init` once. Only after successful outermost native `init` returns on the main thread, and only if the native manager is not already muted and has not recorded manual-open intent, claim the one process-local opportunity and call its existing `setShouldMute:YES` at most once. ABI, thread, manager, preference, or state uncertainty fails closed; no retry on later playback.
- The Hook keeps `%orig` directly inside the init-family method and passes the result to a stack-local scope unwound by `@finally`; it does not wrap/replace the native initializer with a block. Native result identity and thrown exceptions are preserved.
- The verified Kuaishou 14.11.10/build 10118 `init` automatically calls `setMunualOpen:YES` from inside its native initializer. The observed init flow is main-thread / same receiver; the native init dispatcher sends that one YES while the native manual flag is still false.
- During that same initialization window, only the first YES on the main thread for the active, outermost, unambiguous scope and same receiver is considered the init automatic open. It is normalized to native NO only if the feature was enabled at launch and the one-shot policy is still armed; this keeps native `manual=false` so the one startup mute claim remains eligible. The per-scope allowance is spent before policy gating, so repeated YES calls in the scope cannot be normalized.
- Subsequent YES within the scope, any nested/ambiguous scope, other threads or receivers, and all out-of-scope user open requests are forwarded as native YES and give control back to the native audio/UI path. `manual:NO` stays NO. On exceptional or changed init results the launch opportunity is consumed rather than deferred.
- No per-play hook, timer, audio-session hook, `MPVolumeView` write, playback-player volume write, or system-volume write is added. Normal native mute and audio controls remain owners after the one startup decision.
- The setting is an independent optional card. A native setting factory/ABI failure omits only this card; the existing settings remain available. Its callback validates exact cell/switch/item/key identity.

## Verification performed

- v47 reproduced the audible first play. The fixed return-address gate is invalid: dyld image 0 was injected `systemhook`, and the captured caller was in a no-access trampoline. The current candidate removes that gate.
- If either verified user-input hook is unavailable or has the wrong runtime ABI, the installer declines this optional enhancement rather than normalizing an unknown `YES`. A changed hardware-volume callback may conservatively hand control to native; this is intentionally fail-open to avoid suppressing user volume controls, but may skip startup mute for system-driven volume changes.
- The icon processor is statically declared in the 14.11.20/build 10129 class dump; this does not prove its exact implementation or event semantics on 14.11.10/build 10118. Hardware-volume selector/ABI has historical 10118 runtime evidence, but the new event marker has not yet been verified on a clean device launch. Do not treat the marker tests or target-object compilation as production event-flow proof.
- Host verification for the current candidate passed: 36 Python source-contract/model scripts (585 unique unittests), 12 C11 strategy programs, and C11/C++17 policy tests each with 23,736 assertions. Five related Objective-C/Logos modules compiled to 10 arm64/arm64e Mach-O target objects. These checks are not Theos packaging or device acceptance.
- Remaining: 14.11.10 event-marker runtime traces, cold-start first-play mute, hardware-volume handoff, icon click handoff. No commit, push, build, install or release has occurred for this candidate.
