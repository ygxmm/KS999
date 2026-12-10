#import "KS999FollowDetail.h"
#import <objc/runtime.h>
#include <string.h>

%group KS999FollowDetailMedia
%hook KS999KwaiPhotoComponent
- (void)_resetComponentFrameForSimplifyAdaption {
    ks999_runFollowPhotoLayout(self, ^{ %orig; });
}
%end
%hook KS999KwaiFollowPhotoHelper
+ (id)photoLayoutConfigWith:(id)config andViewModel:(id)viewModel {
    return ks999_buildFollowPhotoConfig(config, viewModel, ^id { return %orig(config, viewModel); });
}
%end
%hook KS999KwaiDetailBottom
- (void)_updateContentSubViewsWithFeed:(id)feed {
    ks999_updateDetailBottom(self, YES, ^{ %orig(feed); });
}
- (void)layoutContentView {
    ks999_updateDetailBottom(self, NO, ^{ %orig; });
}
%end
%hook KS999KwaiCommentInputContainer
- (void)layoutSubviews {
    ks999_updateDetailInput(self, NO, ^{ %orig; });
}
%end
%hook KS999KwaiCommentInput
- (void)layoutSubviews {
    ks999_updateDetailInput(self, NO, ^{ %orig; });
}
- (void)refreshBackgroundAndSeparatorColorsForTraitCollection:(UITraitCollection *)traits isVideoDarkStyle:(BOOL)dark {
    ks999_updateDetailInput(self, YES, ^{ %orig(traits, dark); });
}
%end
%end

// 独立可选能力：旧构建缺失/ABI 不符时不影响详情主组安装。
%group KS999FollowDetailCommentClose
%hook KS999KwaiDetailBottomCommentClose
- (void)setIsShowingSlideCommentView:(BOOL)showing {
    ks999_updateDetailBottom(self, NO, ^{ %orig(showing); });
}
%end
%end

%group KS999FollowDetailShade
%hook KS999KwaiFollowDetail

- (void)p_applyFixedColorViewBackgroundWithReason:(id)reason {
    %orig(reason);
    ks999_reconcileDetailShade(self);
}

%end
%end

// 实测同版原生渐变高度事务；只在该组件原生计算结束后接入唯一协调器。
%group KS999FollowDetailGradient
%hook KS999KwaiDetailGradient
- (void)_updateGradientViewHeight {
    ks999_runDetailGradientLayout(self, ^{ %orig; });
}
%end
%end

static BOOL ks999_followMethod(Method method, unsigned count, const char *result) {
    if (!method || method_getNumberOfArguments(method) != count) return NO;
    char type[128] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (strcmp(type, result) != 0) return NO;
    for (unsigned index = 2; index < count; index++) {
        method_getArgumentType(method, index, type, sizeof(type));
        if (strcmp(type, "@") != 0) return NO;
    }
    return YES;
}
static BOOL ks999_followBoolSetter(Method method) {
    if (!method || method_getNumberOfArguments(method) != 3) return NO;
    char type[64] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (strcmp(type, @encode(void)) != 0) return NO;
    method_getArgumentType(method, 0, type, sizeof(type));
    if (strcmp(type, @encode(id)) != 0) return NO;
    method_getArgumentType(method, 1, type, sizeof(type));
    if (strcmp(type, @encode(SEL)) != 0) return NO;
    method_getArgumentType(method, 2, type, sizeof(type));
    return strcmp(type, @encode(BOOL)) == 0;
}
BOOL ks999_installFollowDetailHooks(void) {
    static BOOL installed;
    if (installed) return YES;
    Class photo = objc_lookUpClass("KSTabBarFeedPhotoComponent");
    Class helper = objc_lookUpClass("KSSlideFeedPhotoLayoutHelper");
    Class bottom = objc_lookUpClass("KSGRMBottomViewComponent");
    Class fake = objc_lookUpClass("KSTabCommentFakeInputView");
    Class container = objc_lookUpClass("KSCommentFakeInputViewContainer");
    Class input = objc_lookUpClass("KSSlideFeedPhotoLayoutConfig");
    Class detail = objc_lookUpClass("KSTabBarNewSlideFeedViewController");
    Class gradient = objc_lookUpClass("KSSlideGradientComponent");
    Method refresh = class_getInstanceMethod(fake, @selector(refreshBackgroundAndSeparatorColorsForTraitCollection:isVideoDarkStyle:));
    char arg[64]={0},ret[64]={0};
    if (!refresh || method_getNumberOfArguments(refresh)!=4) return NO;
    method_getReturnType(refresh,ret,sizeof(ret));
    method_getArgumentType(refresh,2,arg,sizeof(arg));
    if (strcmp(ret,@encode(void)) || strcmp(arg,@encode(id))) return NO;
    method_getArgumentType(refresh,3,arg,sizeof(arg));
    if (strcmp(arg,@encode(BOOL))) return NO;
    if (!photo || !helper || !bottom || !input || !fake || !container ||
        !ks999_followMethod(class_getInstanceMethod(photo, @selector(_resetComponentFrameForSimplifyAdaption)), 2, @encode(void)) ||
        !ks999_followMethod(class_getClassMethod(helper, @selector(photoLayoutConfigWith:andViewModel:)), 4, @encode(id)) ||
        !ks999_followMethod(class_getInstanceMethod(bottom, @selector(_updateContentSubViewsWithFeed:)), 3, @encode(void)) ||
        !ks999_followMethod(class_getInstanceMethod(bottom, @selector(layoutContentView)), 2, @encode(void)) ||
        !ks999_followMethod(class_getInstanceMethod(container, @selector(layoutSubviews)), 2, @encode(void)) ||
        !ks999_followMethod(class_getInstanceMethod(fake, @selector(layoutSubviews)), 2, @encode(void)) ||
        !class_getInstanceMethod(input, @selector(setFeedBottomBarHeight:)) ||
        !class_getInstanceMethod(bottom, @selector(backgroundView))) return NO;
    %init(KS999FollowDetailMedia, KS999KwaiPhotoComponent = photo,
        KS999KwaiFollowPhotoHelper = helper, KS999KwaiDetailBottom = bottom,
        KS999KwaiCommentInputContainer = container, KS999KwaiCommentInput = fake);
    Method slideCommentSetter = class_getInstanceMethod(bottom, @selector(setIsShowingSlideCommentView:));
    if (ks999_followBoolSetter(slideCommentSetter)) {
        %init(KS999FollowDetailCommentClose, KS999KwaiDetailBottomCommentClose = bottom);
    }
    if (detail && ks999_followMethod(class_getInstanceMethod(detail,
            @selector(p_applyFixedColorViewBackgroundWithReason:)), 3, @encode(void))) {
        %init(KS999FollowDetailShade, KS999KwaiFollowDetail = detail);
    }
    if (gradient && ks999_followMethod(class_getInstanceMethod(gradient,
            @selector(_updateGradientViewHeight)), 2, @encode(void)) &&
        ks999_followMethod(class_getInstanceMethod(gradient,@selector(containerView)), 2, @encode(id)) &&
        ks999_followMethod(class_getInstanceMethod(gradient,@selector(bottomGradientView)), 2, @encode(id))) {
        %init(KS999FollowDetailGradient, KS999KwaiDetailGradient = gradient);
    }
    installed = YES;
    return YES;
}
