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
    const void *nativeCaller = __builtin_extract_return_addr(__builtin_return_address(0));
    const BOOL forwarded = ks999_startupMuteManualArgument(self, manual, nativeCaller);
    %orig(forwarded, reason);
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
    if (!ks999_startupMuteMethod(cls, @selector(init), "@16@0:8") ||
        !ks999_startupMuteMethod(cls, NSSelectorFromString(@"munualOpen"), "B16@0:8") ||
        !ks999_startupMuteMethod(cls, NSSelectorFromString(@"shouldMute"), "B16@0:8") ||
        !ks999_startupMuteMethod(cls, NSSelectorFromString(@"setShouldMute:"), "v20@0:8B16") ||
        !ks999_startupMuteMethod(cls, NSSelectorFromString(@"setMunualOpen:reason:"), "v28@0:8B16@20")) return NO;
    %init(KS999StartupMuteEntry, KS999KwaiStartupMuteManager = cls);
    installed = YES;
    return YES;
}
