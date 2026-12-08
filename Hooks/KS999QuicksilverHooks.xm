#import "KS999Quicksilver.h"
#import "KS999QuicksilverNative.h"
#import <objc/runtime.h>
#include <string.h>

%group KS999QuicksilverEntry
%hook KS999KwaiQuicksilver
- (id)createPhotoLayoutInfoBy:(id)feed {
    return ks999_runQuicksilverPhotoLayout(self,feed,^id { return %orig(feed); });
}
- (void)setupBottomBar {
    %orig;
    ks999_finishQuicksilverBottomBar(self);
}
%end
%end

static BOOL ks999_quicksilverMethod(Method method, unsigned count, const char *returnType) {
    if (!method || method_getNumberOfArguments(method)!=count) return NO;
    char value[128]={0}; method_getReturnType(method,value,sizeof(value));
    return strcmp(value,returnType)==0;
}
BOOL ks999_installQuicksilverHooks(void) {
    static BOOL installed;
    if (installed) return YES;
    Class cls=objc_lookUpClass("KSQuicksilverViewController");
    if (!cls || !ks999_quicksilverMethod(class_getInstanceMethod(cls,@selector(createPhotoLayoutInfoBy:)),3,@encode(id)) ||
        !ks999_quicksilverMethod(class_getInstanceMethod(cls,@selector(setupBottomBar)),2,@encode(void))) return NO;
    char arg[32]={0};
    method_getArgumentType(class_getInstanceMethod(cls,@selector(createPhotoLayoutInfoBy:)),2,arg,sizeof(arg));
    if (strcmp(arg,@encode(id))!=0) return NO;
    SEL objects[]={@selector(playerView),@selector(barView),@selector(feed),@selector(browseLayoutConfig)};
    for (unsigned i=0;i<sizeof(objects)/sizeof(SEL);i++)
        if (!ks999_quicksilverMethod(class_getInstanceMethod(cls,objects[i]),2,@encode(id))) return NO;
    SEL flags[]={@selector(hasReturnToFeaturedNormally),@selector(hasFallbackToFeatured),
        @selector(shouldUseDuoLayoutRules),@selector(useDuoSingleImageLayout),
        @selector(shouldUseDuoPlayerLayout),@selector(duoUsesPadVideoPolicy)};
    for (unsigned i=0;i<sizeof(flags)/sizeof(SEL);i++)
        if (!ks999_quicksilverMethod(class_getInstanceMethod(cls,flags[i]),2,@encode(BOOL))) return NO;
    Class input=objc_lookUpClass("KSSlideFeedPhotoLayoutConfig");
    Class config=objc_lookUpClass("KSSlideBrowseLayoutConfig");
    Class model=objc_lookUpClass("KSFeedViewModel");
    if (!input || !config || !model ||
        !ks999_quicksilverMethod(class_getInstanceMethod(input,@selector(setSlideVCSize:)),3,@encode(void)) ||
        !class_getInstanceMethod(config,@selector(slideVCSize)) ||
        !class_getInstanceMethod(config,@selector(isTransparentBottomBar)) ||
        !ks999_quicksilverMethod(class_getInstanceMethod(model,@selector(feed)),2,@encode(id))) return NO;
    char sizeArgument[128]={0};
    method_getArgumentType(class_getInstanceMethod(input,@selector(setSlideVCSize:)),2,sizeArgument,sizeof(sizeArgument));
    if (strcmp(sizeArgument,@encode(CGSize))!=0) return NO;
    %init(KS999QuicksilverEntry,KS999KwaiQuicksilver=cls);
    installed=YES;
    return YES;
}
