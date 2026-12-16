#import <objc/runtime.h>
#import <string.h>
#import "KS999StartupMute.h"

// KSSlideMuteManager ABI read back on Kuaishou 14.11.10 / 10118.
// No global player/volume hook and no mutation of native launch preferences.
%group KS999StartupMuteEntry
%hook KS999KwaiStartupMuteManager
- (id)init {
    KS999StartupMuteInitScope scope;
    ks999_startupMuteBeginInitialization(&scope, self);
    id result = nil;
    BOOL completed = NO;
    @try {
        result = %orig;
        completed = YES;
    } @finally {
        ks999_startupMuteEndInitialization(&scope, result, completed);
    }
    return result;
}
- (void)setMunualOpen:(BOOL)manual reason:(id)reason {
    const BOOL forwarded = ks999_startupMuteManualArgument(self, manual);
    %orig(forwarded, reason);
}
- (void)handleVolumeChangeWith:(double)volume previousVolume:(double)previousVolume {
    // This native handler immediately precedes the manual-open setter on the
    // captured hardware-volume path. Treat any observed delta conservatively:
    // system/automatic volume changes remain a possible false-positive source.
    if (volume != previousVolume) ks999_startupMuteNoteUserIntent();
    %orig(volume, previousVolume);
}
%end
%end

%group KS999StartupMuteIconIntentEntry
%hook KS999KwaiStartupMuteTabbarProvider
- (void)processor_musicMuteEvent {
    // Protocol event handler for the tab-bar mute control, not the provider's
    // volume-refresh callback. Record intent before native mute dispatch.
    ks999_startupMuteNoteUserIntent();
    %orig;
}
%end
%end

static BOOL ks999_startupMuteMethod(Class cls, SEL sel, const char *encoding) {
    Method method = cls ? class_getInstanceMethod(cls, sel) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && strcmp(actual, encoding) == 0;
}

BOOL ks999_installStartupMuteHooks(void) {
    static BOOL installed;
    if (installed) return YES;
    Class cls = objc_lookUpClass("KSSlideMuteManager");
    Class tabbarProvider = objc_lookUpClass("KSTabbarMuteDishDataProvider");
    // No normalization is installed unless both verified source markers are
    // available. This makes an unknown target preserve native startup open.
    if (!ks999_startupMuteMethod(cls, @selector(init), "@16@0:8") ||
        !ks999_startupMuteMethod(cls, NSSelectorFromString(@"munualOpen"), "B16@0:8") ||
        !ks999_startupMuteMethod(cls, NSSelectorFromString(@"shouldMute"), "B16@0:8") ||
        !ks999_startupMuteMethod(cls, NSSelectorFromString(@"setShouldMute:"), "v20@0:8B16") ||
        !ks999_startupMuteMethod(cls, NSSelectorFromString(@"setMunualOpen:reason:"), "v28@0:8B16@20") ||
        !ks999_startupMuteMethod(cls, NSSelectorFromString(@"handleVolumeChangeWith:previousVolume:"), "v32@0:8d16d24") ||
        !ks999_startupMuteMethod(tabbarProvider, NSSelectorFromString(@"processor_musicMuteEvent"), "v16@0:8")) return NO;
    %init(KS999StartupMuteEntry, KS999KwaiStartupMuteManager = cls);
    %init(KS999StartupMuteIconIntentEntry,
          KS999KwaiStartupMuteTabbarProvider = tabbarProvider);
    installed = YES;
    return YES;
}
