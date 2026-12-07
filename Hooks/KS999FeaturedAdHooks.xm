#import <objc/runtime.h>
#import <string.h>
#import <limits.h>
#import "KS999Config.h"
#import "KS999FeaturedAdNative.h"
#import "KS999FeaturedAdPolicy.h"

%group KS999FeaturedAdEntry
%hook KS999KwaiFeaturedModelFilter

+ (BOOL)featuredFilter:(id)feed {
    const BOOL nativeAllowed = %orig(feed);
    const BOOL enabled = ks999_isFeaturedAdFilterEnabled();
    if (!nativeAllowed || !enabled) return nativeAllowed;
    Class feedClass = objc_lookUpClass("KSFeed");
    const BOOL knownFeed = feedClass && [feed isKindOfClass:feedClass] &&
        [feed respondsToSelector:@selector(kIsAd)];
    const BOOL isAd = knownFeed ? [feed kIsAd] : NO;
    return ks999_featuredFeedAllowed(nativeAllowed, enabled, knownFeed, isAd);
}

%end
%end

static BOOL ks999_adMethodType(Method method, unsigned int argument, const char *expected) {
    if (!method) return NO;
    char actual[32] = {0};
    if (argument == UINT_MAX) method_getReturnType(method, actual, sizeof(actual));
    else method_getArgumentType(method, argument, actual, sizeof(actual));
    return strcmp(actual, expected) == 0;
}

BOOL ks999_installFeaturedAdHooks(void) {
    static BOOL installed;
    if (installed) return YES;
    Class filter = objc_lookUpClass("KSPageModelFilter");
    Class feed = objc_lookUpClass("KSFeed");
    Method gate = filter ? class_getClassMethod(filter, @selector(featuredFilter:)) : NULL;
    Method marker = feed ? class_getInstanceMethod(feed, @selector(kIsAd)) : NULL;
    // 不把其他版本的同名方法当作已验证入口，也不扩大到全局模型或视图 Hook。
    if (!gate || !marker || method_getNumberOfArguments(gate) != 3 ||
        method_getNumberOfArguments(marker) != 2 ||
        !ks999_adMethodType(gate, UINT_MAX, @encode(BOOL)) ||
        !ks999_adMethodType(gate, 2, @encode(id)) ||
        !ks999_adMethodType(marker, UINT_MAX, @encode(BOOL))) return NO;
    %init(KS999FeaturedAdEntry, KS999KwaiFeaturedModelFilter = filter);
    installed = YES;
    return YES;
}
