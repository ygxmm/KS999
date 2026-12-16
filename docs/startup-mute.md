# Startup mute enhancement (local source candidate)

Baseline: `main` at `676067807d3bb94214a286858ba9b1d8947eee95` (RootHide v44 behavior preserved). This feature remains an **uncommitted local source candidate**; no package, device activation, push, or user acceptance is claimed.

## Contract

- Setting title: `启动默认静音增强`; its single key is `com.ygxmm.ks999.startup_mute`.
- Missing preference reads `false`; viewing settings does not create a default. The selected launch value is frozen once per process. Toggling it affects the next cold launch, not the current process.
- If enabled, observe the existing `KSSlideMuteManager -init` once. Only after successful outermost native `init` returns on the main thread, and only if the native manager is not already muted and has not recorded manual-open intent, claim the one process-local opportunity and call its existing `setShouldMute:YES` at most once. ABI, thread, manager, preference, or state uncertainty fails closed; no retry on later playback.
- The Hook keeps `%orig` directly inside the init-family method and passes the result to a `@finally` depth tracker; it does not wrap/replace the native initializer with a block. Native result identity and thrown exceptions are preserved.
- The existing `setMunualOpen:reason:` records `manual=YES` **before** native dispatch. This revokes any unconsumed start-mute opportunity. It does not touch player/system volume. Dynamic observation confirmed the volume-key handler calls this native method with YES; the icon control path was not independently identified in the capture, so icon parity remains a native-path inference rather than a separately verified event.
- No per-play hook, timer, audio-session hook, `MPVolumeView` write, playback-player volume write, or system-volume write is added. Normal native mute and audio controls remain owners after the one startup decision.
- The setting is an independent optional card. A native setting factory/ABI failure omits only this card; the existing settings remain available. Its callback validates exact cell/switch/item/key identity.

## Verification performed

- Live one-time read-only capture on Kuaishou 14.11.10 / build 10118, loaded KS999 v44: startup set/get/play events were observed on the main thread; hooks and pending callbacks returned to zero and the observer was unloaded. Separate same-process manual capture recorded five `handleVolumeChangeWith:previousVolume:` events, followed by `setMunualOpen:reason:YES`, with native manual true / mute false. This demonstrates the native takeover path for the volume-key flow, not a new build or icon-specific acceptance.
- Production state-policy C11 and C++17 tests: 23,619 checks each.
- Project Python contract scripts (36): 580 unique unit tests passed, including the startup runtime/settings contracts. The existing exact config-key contract was extended to recognize the new key.
- Final Objective-C/Logos sources converted and compiled as arm64 and arm64e target Mach-O objects for `KS999StartupMute.m`, `KS999Config.m`, `KS999SettingsController.m`, `KS999StartupMuteHooks.xm` and `KS999Main.xm` (10 objects).
- Independent code reviewer timed out without a deliverable; final state, source diff, and tests were manually reviewed. Static/build checks do not prove runtime target installation, package signing, new-version cold-launch behavior, exact first-play persistence semantics, or icon-button dynamic routing.

Next authorized gate is user decision to commit/push and invoke RootHide CI. Do not infer that from this local source work.
