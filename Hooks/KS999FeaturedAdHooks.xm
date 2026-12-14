#import <objc/runtime.h>
#import <objc/message.h>
#import "KS999FeaturedVideoPolicy.h"
#import <string.h>
#import <limits.h>
#import "KS999Config.h"
#import "KS999FeaturedAdNative.h"
#import "KS999FeaturedAdPolicy.h"

static BOOL ks999_adAllowedAfterNative(id feed, BOOL nativeAllowed) {
    const BOOL enabled = ks999_isFeaturedAdFilterEnabled();
    if (!nativeAllowed || !enabled) return nativeAllowed;
    Class feedClass = objc_lookUpClass("KSFeed");
    const BOOL knownFeed = feedClass && [feed isKindOfClass:feedClass] &&
        [feed respondsToSelector:@selector(kIsAd)];
    const BOOL isAd = knownFeed ? [feed kIsAd] : NO;
    return ks999_featuredFeedAllowed(nativeAllowed, enabled, knownFeed, isAd);
}

// Only the Featured page's per-work gate uses this rule. The other gates and
// shared list outputs have no reliable Featured identity.
static BOOL ks999_featuredWorkExpired(id feed) {
    const NSUInteger days = ks999_featuredVideoDays();
    if (!days || !feed) return NO;
    Class work = objc_lookUpClass("KSFeed");
    Class live = objc_lookUpClass("KSLiveFeed");
    if (!work || ![feed isKindOfClass:work] || (live && [feed isKindOfClass:live])) return NO;

    // Same NSNumber getter observed for the native publication-time row. Check
    // the actual receiver (including KVO subclasses) before typed dispatch.
    SEL selector = NSSelectorFromString(@"timestamp");
    Method method = class_getInstanceMethod(object_getClass(feed), selector);
    const char *encoding = method ? method_getTypeEncoding(method) : NULL;
    if (!encoding || strcmp(encoding, "@16@0:8") != 0) return NO;
    @try {
        id value = ((id (*)(id, SEL))objc_msgSend)(feed, selector);
        if (![value isKindOfClass:NSNumber.class] ||
            CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
        return ks999_featuredVideoExpired((uint32_t)days, [value doubleValue],
                                          NSDate.date.timeIntervalSince1970);
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

%group KS999FeaturedAdEntry
%hook KS999KwaiFeaturedModelFilter

+ (BOOL)featuredFilter:(id)feed {
    const BOOL nativeAllowed = %orig(feed);
    return ks999_adAllowedAfterNative(feed, nativeAllowed) && !ks999_featuredWorkExpired(feed);
}
+ (BOOL)thanosFilter:(id)feed {
    const BOOL nativeAllowed = %orig(feed);
    return ks999_adAllowedAfterNative(feed, nativeAllowed);
}
+ (BOOL)followSlideFilter:(id)feed {
    const BOOL nativeAllowed = %orig(feed);
    return ks999_adAllowedAfterNative(feed, nativeAllowed);
}

%end
%end

static id ks999_adListAfterNative(id output) {
    if (!ks999_isFeaturedAdFilterEnabled() || ![output isKindOfClass:NSArray.class]) return output;
    NSArray *feeds=output;
    // 只收紧已完成的原生列表；对象型/分组结果不猜内部结构，普通内容顺序保持。
    NSMutableIndexSet *ads=[NSMutableIndexSet indexSet];
    [feeds enumerateObjectsUsingBlock:^(id feed, NSUInteger i, BOOL *stop) {
        if (!ks999_adAllowedAfterNative(feed, YES)) [ads addIndex:i];
    }];
    if (!ads.count) return output;
    NSMutableArray *filtered=[feeds mutableCopy];
    [filtered removeObjectsAtIndexes:ads];
    return [output isKindOfClass:NSMutableArray.class] ? filtered : [filtered copy];
}
%group KS999FeedAdListFilters
%hook KS999KwaiBrowseAdListFilter
- (id)filterOutput:(id)output { return ks999_adListAfterNative(%orig(output)); }
%end
%hook KS999KwaiProfileAdModel
- (id)filterFeeds:(id)feeds { return ks999_adListAfterNative(%orig(feeds)); }
%end
%hook KS999KwaiFollowAdModel
- (id)validFeedsWithObjects:(id)feeds { return ks999_adListAfterNative(%orig(feeds)); }
%end
%hook KS999KwaiLocalAdModel
- (id)validFeedsWithObjects:(id)feeds { return ks999_adListAfterNative(%orig(feeds)); }
%end
%end

// KSPageModel通用feed输出入口：仅移除扁平数组中已标记KSFeed广告。
%group KS999PageModelAdFilter
%hook KS999KwaiBasePageModel
- (void)updateModelOutput:(id)output {
    %orig(ks999_adListAfterNative(output));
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
    static BOOL installed, listsInstalled, pageModelInstalled;
    if (installed && listsInstalled && pageModelInstalled) return YES;
    Class feed = objc_lookUpClass("KSFeed");
    Method marker = feed ? class_getInstanceMethod(feed, @selector(kIsAd)) : NULL;
    if (!marker || method_getNumberOfArguments(marker) != 2 ||
        !ks999_adMethodType(marker, UINT_MAX, @encode(BOOL))) return NO;
    if (!installed) {
        Class filter = objc_lookUpClass("KSPageModelFilter");
        if (!filter) return NO;
        SEL selectors[] = {@selector(featuredFilter:), @selector(thanosFilter:), @selector(followSlideFilter:)};
        for (NSUInteger i=0;i<sizeof(selectors)/sizeof(SEL);i++) {
            Method gate=class_getClassMethod(filter,selectors[i]);
            if (!gate || method_getNumberOfArguments(gate)!=3 ||
                !ks999_adMethodType(gate,UINT_MAX,@encode(BOOL)) ||
                !ks999_adMethodType(gate,2,@encode(id))) return NO;
        }
        %init(KS999FeaturedAdEntry, KS999KwaiFeaturedModelFilter = filter);
        installed = YES;
    }
    if (!listsInstalled) {
        Class browse=objc_lookUpClass("KSTBrowseFeedListFilter");
        Class profile=objc_lookUpClass("KSProfileSlideDataModel");
        Class follow=objc_lookUpClass("KSThanosFollowFeedsViewModel");
        Class local=objc_lookUpClass("KSThanosLocalFeedsViewModel");
        Class classes[]={browse,profile,follow,local};
        SEL selectors[]={@selector(filterOutput:),@selector(filterFeeds:),
                         @selector(validFeedsWithObjects:),@selector(validFeedsWithObjects:)};
        for (NSUInteger i=0;i<4;i++) {
            Method m=classes[i]?class_getInstanceMethod(classes[i],selectors[i]):NULL;
            if (!m || method_getNumberOfArguments(m)!=3 ||
                !ks999_adMethodType(m,UINT_MAX,@encode(id)) ||
                !ks999_adMethodType(m,2,@encode(id))) return NO;
        }
        %init(KS999FeedAdListFilters,KS999KwaiBrowseAdListFilter=browse,KS999KwaiProfileAdModel=profile,
            KS999KwaiFollowAdModel=follow,KS999KwaiLocalAdModel=local);
        listsInstalled=YES;
    }
    if (!pageModelInstalled) {
        Class pageModel=objc_lookUpClass("KSPageModel");
        Method update=pageModel?class_getInstanceMethod(pageModel,@selector(updateModelOutput:)):NULL;
        if (update && method_getNumberOfArguments(update)==3 &&
            ks999_adMethodType(update,UINT_MAX,@encode(void)) &&
            ks999_adMethodType(update,2,@encode(id))) {
            %init(KS999PageModelAdFilter,KS999KwaiBasePageModel=pageModel);
            pageModelInstalled=YES;
        }
    }
    return installed && listsInstalled && pageModelInstalled;
}
