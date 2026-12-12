#import "KS999HotEntry.h"
#import "KS999HotEntryNative.h"

%group KS999HotEntryOptional
%hook KS999HotEntryProvider
- (id)getModel {
    id originalModel = %orig;
    return ks999_filterHotEntryModel(self, originalModel);
}
%end
%end

BOOL ks999_installHotEntryHooks(void) {
    static BOOL installed;
    if (installed) return YES;
    Class provider = NSClassFromString(@"KSSlideBottomCommonEntryProvider");
    if (!provider || !ks999_hotEntryMethodMatches(
        class_getInstanceMethod(provider, @selector(getModel)), @encode(id))) return NO;
    %init(KS999HotEntryOptional, KS999HotEntryProvider = provider);
    installed = YES;
    return YES;
}
