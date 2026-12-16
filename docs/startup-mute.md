# Startup mute initialization-source fix

Baseline: `main` at `abc693bf31fd97b1c7449fdeb15576aba21ef47a` (RootHide v46). The fix replaces the faulty source classification in the same production modules; it does not add a parallel Hook or change the accepted v44 comment-viewport behavior.

## Contract

- Setting title: `启动默认静音增强`; its single key is `com.ygxmm.ks999.startup_mute`.
- Missing preference reads `false`; viewing settings does not create a default. The selected launch value is frozen once per process. Toggling it affects the next cold launch, not the current process.
- If enabled, observe the existing `KSSlideMuteManager -init` once. Only after successful outermost native `init` returns on the main thread, and only if the native manager is not already muted and has not recorded manual-open intent, claim the one process-local opportunity and call its existing `setShouldMute:YES` at most once. ABI, thread, manager, preference, or state uncertainty fails closed; no retry on later playback.
- The Hook keeps `%orig` directly inside the init-family method and passes the result to a stack-local scope unwound by `@finally`; it does not wrap/replace the native initializer with a block. Native result identity and thrown exceptions are preserved.
- The verified Kuaishou 14.11.10/build 10118 `init` contains one automatic `setMunualOpen:YES` callsite at main-image offset `0x0c95ac38` (runtime capture PC `0x111732c38`, main image base `0x104dd8000`). Only that exact same-thread, same-receiver, first call inside an unambiguous init scope is forwarded as native `NO`; the native manual bit therefore stays false. Every other YES (including the volume-key and future icon route) is forwarded unchanged to the native implementation, so the later native open path can transition false→true and unmute normally. On unsupported app builds or caller offsets, the gate fails closed and preserves native behavior.
- No per-play hook, timer, audio-session hook, `MPVolumeView` write, playback-player volume write, or system-volume write is added. Normal native mute and audio controls remain owners after the one startup decision.
- The setting is an independent optional card. A native setting factory/ABI failure omits only this card; the existing settings remain available. Its callback validates exact cell/switch/item/key identity.

## Verification performed

- A one-time read-only cold capture on Kuaishou 14.11.10/build 10118 with RootHide v46 loaded directly confirmed the root cause: one main-thread `KSSlideMuteManager.init`, then `setMunualOpen:YES` from the native caller at main-image offset `0x0c95ac38`; it changed native `manual=false,mute=true` to `manual=true,mute=false`, the startup opportunity remained unconsumed, and the first player `play` occurred unmuted. The user-facing volume path is separately confirmed to use this native setter.
- The candidate compares the build-specific return PC with `_dyld_get_image_header(0)` before `%orig`; other callers are forwarded unchanged. A direct read-only attach confirmed `Process.mainModule.base=0x104dd8000` on the captured same PID, making the captured caller offset exactly `0x0c95ac38`. A later attempt to compare the dyld header and Frida base dynamically timed out; that additional runtime check is not claimed.
- Final local verification passed: 36 Python source-contract/model scripts (584 unique unittests), 12 C11 policy programs, startup policy C11/C++17 each 23,675 checks, 8,081 production color-parser cases, and five relevant Objective-C/Logos modules compiled to 10 arm64/arm64e Mach-O target objects. Source contracts and host policy models do not constitute UIKit/device acceptance.
- Independent reviewers timed out without a final-version sign-off; the main assistant completed the final source/ABI/ownership and regression review. No post-fix device run, installation, or icon-specific dynamic acceptance is claimed. Commit, CI and artifact identities are recorded separately in the build handoff.
