#import <objc/runtime.h>
#import <string.h>
#import <limits.h>
#import "KS999LivePreview.h"

%group KS999LivePreviewEntry
%hook KS999KwaiLivePreview
- (void)viewWillAppear:(BOOL)animated {
    %orig(animated);
    ks999_updateLivePreviewControls(self);
}
- (void)viewDidLayoutSubviews {
    %orig;
    ks999_updateLivePreviewControls(self);
}
- (void)viewDidDisappear:(BOOL)animated {
    %orig(animated);
    ks999_restoreLivePreviewControls(self);
}
%end
%hook KS999KwaiLivePreviewV2Layout
- (void)layoutWithAnimation {
    ks999_runLivePreviewLayout(self, ^{ %orig; });
}
%end
%end

static BOOL ks999_liveMethod(Method method, unsigned int count, const char *result) {
    if (!method || method_getNumberOfArguments(method) != count) return NO;
    char type[64] = {0};
    method_getReturnType(method, type, sizeof(type));
    return strcmp(type, result) == 0;
}

BOOL ks999_installLivePreviewHooks(void) {
    static BOOL installed;
    if (installed) return YES;
    Class preview = objc_lookUpClass("KSLivePreviewViewController");
    Class layout = objc_lookUpClass("KSLivePreviewV2ViewLayout");
    Class embed = objc_lookUpClass("KSTEmbedLiveViewController");
    if (!preview || !layout || !embed ||
        !ks999_liveMethod(class_getInstanceMethod(preview, @selector(viewWillAppear:)), 3, @encode(void)) ||
        !ks999_liveMethod(class_getInstanceMethod(preview, @selector(viewDidLayoutSubviews)), 2, @encode(void)) ||
        !ks999_liveMethod(class_getInstanceMethod(preview, @selector(viewDidDisappear:)), 3, @encode(void)) ||
        !ks999_liveMethod(class_getInstanceMethod(layout, @selector(layoutWithAnimation)), 2, @encode(void))) return NO;
    SEL previewGetters[] = {@selector(layout), @selector(removableContainerView)};
    SEL layoutGetters[] = {@selector(container), @selector(innerContentView), @selector(bottomContainerView), @selector(realContentView)};
    for (unsigned int i = 0; i < sizeof(previewGetters) / sizeof(SEL); i++)
        if (!ks999_liveMethod(class_getInstanceMethod(preview, previewGetters[i]), 2, @encode(id))) return NO;
    for (unsigned int i = 0; i < sizeof(layoutGetters) / sizeof(SEL); i++)
        if (!ks999_liveMethod(class_getInstanceMethod(layout, layoutGetters[i]), 2, @encode(id))) return NO;
    char argument[16] = {0};
    method_getArgumentType(class_getInstanceMethod(preview, @selector(viewDidDisappear:)), 2, argument, sizeof(argument));
    if (strcmp(argument, @encode(BOOL))) return NO;
    method_getArgumentType(class_getInstanceMethod(preview, @selector(viewWillAppear:)), 2, argument, sizeof(argument));
    if (strcmp(argument, @encode(BOOL))) return NO;
    %init(KS999LivePreviewEntry, KS999KwaiLivePreview = preview, KS999KwaiLivePreviewV2Layout = layout);
    installed = YES;
    return YES;
}
