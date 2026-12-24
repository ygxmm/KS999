#import <objc/runtime.h>
#import <objc/message.h>
#import "KS999FeaturedVideoPolicy.h"
#import <string.h>
#import <limits.h>
#import "KS999Config.h"
#import "KS999FeaturedAdNative.h"
#import "KS999FeaturedAdPolicy.h"

typedef struct {
    BOOL filterAds;
    BOOL filterLive;
    NSUInteger days;
    Class live;
    Class liveCard;
    Class work;
    Class aiMessage;
} KS999FeedRules;

// Only featuredFilter: proves Featured scope. Snapshot once per batch, not per row.
static KS999FeedRules ks999_feedRules(BOOL featured) {
    KS999FeedRules rules;
    rules.filterAds = ks999_isFeaturedAdFilterEnabled();
    rules.filterLive = ks999_filterApplies(ks999_liveFilterMode(), featured);
    rules.days = featured ? ks999_featuredVideoDays() : 0;
    rules.live = (rules.filterLive || rules.days) ? objc_lookUpClass("KSLiveFeed") : Nil;
    rules.liveCard = rules.filterLive && rules.live ? objc_lookUpClass("KSHomeLiveCardFeed") : Nil;
    rules.aiMessage = ks999_filterApplies(ks999_aiFilterMode(), featured)
        ? objc_lookUpClass("KSDisclaimergeMessage") : Nil;
    rules.work = (rules.filterAds || rules.days || rules.aiMessage) ? objc_lookUpClass("KSFeed") : Nil;
    return rules;
}

// Check the concrete receiver's no-argument object getter, including KVO subclasses.
static id ks999_feedObject(id feed, SEL selector) {
    Method method = class_getInstanceMethod(object_getClass(feed), selector);
    const char *encoding = method ? method_getTypeEncoding(method) : NULL;
    if (!encoding || strcmp(encoding, "@16@0:8") != 0) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(feed, selector);
}

// Missing or changed accessors must not pass even a negative test.
static BOOL ks999_feedFlagMatches(id receiver, SEL selector, BOOL expected) {
    Method method = class_getInstanceMethod(object_getClass(receiver), selector);
    const char *encoding = method ? method_getTypeEncoding(method) : NULL;
    if (!encoding || encoding[0] != @encode(BOOL)[0] || strcmp(encoding + 1, "16@0:8") != 0) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(receiver, selector) == expected;
}

// Only the work disclosure is relevant. Ignore user text, effects and AI tools.
static BOOL ks999_markedAIVideo(id feed, Class messageClass) {
    @try {
        id message = ks999_feedObject(feed, NSSelectorFromString(@"disclaimerMsgV2"));
        return [message isKindOfClass:messageClass] &&
            ks999_feedFlagMatches(message, NSSelectorFromString(@"addAiMark"), YES) &&
            ks999_feedFlagMatches(feed, NSSelectorFromString(@"isVideo"), YES) &&
            ks999_feedFlagMatches(feed, NSSelectorFromString(@"isImage"), NO) &&
            ks999_feedFlagMatches(feed, NSSelectorFromString(@"isImageCollection"), NO) &&
            ks999_feedFlagMatches(feed, NSSelectorFromString(@"isKAtlasPhotos"), NO) &&
            ks999_feedFlagMatches(feed, NSSelectorFromString(@"isLivePhoto"), NO);
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static BOOL ks999_featuredWorkExpired(id feed, NSUInteger days) {
    @try {
        id value = ks999_feedObject(feed, NSSelectorFromString(@"timestamp"));
        if (![value isKindOfClass:NSNumber.class] ||
            CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
        return ks999_featuredVideoExpired((uint32_t)days, [value doubleValue],
                                          NSDate.date.timeIntervalSince1970);
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static BOOL ks999_feedAllowedAfterNative(id feed, BOOL nativeAllowed, KS999FeedRules rules) {
    if (!nativeAllowed || !feed) return nativeAllowed;
    // Live cards are not KSFeed. A creator's live status or a Live Photo is not a live card.
    if (rules.live && [feed isKindOfClass:rules.live]) return !rules.filterLive;
    if (rules.liveCard && [feed isKindOfClass:rules.liveCard]) {
        @try {
            id bound = ks999_feedObject(feed, NSSelectorFromString(@"homeCardLiveFeed"));
            return ![bound isKindOfClass:rules.live];
        } @catch (__unused NSException *exception) {
            return YES;
        }
    }
    const BOOL knownFeed = rules.work && [feed isKindOfClass:rules.work];
    const BOOL isAd = rules.filterAds && knownFeed && [feed respondsToSelector:@selector(kIsAd)] && [feed kIsAd];
    if (!ks999_featuredFeedAllowed(nativeAllowed, rules.filterAds, knownFeed, isAd)) return NO;
    if (knownFeed && rules.aiMessage && ks999_markedAIVideo(feed, rules.aiMessage)) return NO;
    return !knownFeed || !rules.days || !ks999_featuredWorkExpired(feed, rules.days);
}

%group KS999FeaturedAdEntry
%hook KS999KwaiFeaturedModelFilter

+ (BOOL)featuredFilter:(id)feed {
    const BOOL nativeAllowed = %orig(feed);
    return ks999_feedAllowedAfterNative(feed, nativeAllowed, ks999_feedRules(YES));
}
+ (BOOL)thanosFilter:(id)feed {
    const BOOL nativeAllowed = %orig(feed);
    return ks999_feedAllowedAfterNative(feed, nativeAllowed, ks999_feedRules(NO));
}
+ (BOOL)followSlideFilter:(id)feed {
    const BOOL nativeAllowed = %orig(feed);
    return ks999_feedAllowedAfterNative(feed, nativeAllowed, ks999_feedRules(NO));
}

%end
%end

static id ks999_filterFeedList(id output) {
    const KS999FeedRules rules = ks999_feedRules(NO);
    if ((!rules.live && !rules.work) || ![output isKindOfClass:NSArray.class]) return output;
    NSArray *feeds = output;
    NSMutableIndexSet *removed = nil;
    NSUInteger index = 0;
    for (id feed in feeds) {
        if (!ks999_feedAllowedAfterNative(feed, YES, rules)) {
            if (!removed) removed = [NSMutableIndexSet indexSet];
            [removed addIndex:index];
        }
        ++index;
    }
    if (!removed) return output;
    NSMutableArray *filtered = [feeds mutableCopy];
    [filtered removeObjectsAtIndexes:removed];
    return [output isKindOfClass:NSMutableArray.class] ? filtered : [filtered copy];
}
%group KS999FeedAdListFilters
%hook KS999KwaiBrowseAdListFilter
- (id)filterOutput:(id)output { return ks999_filterFeedList(%orig(output)); }
%end
%hook KS999KwaiProfileAdModel
- (id)filterFeeds:(id)feeds { return ks999_filterFeedList(%orig(feeds)); }
%end
%hook KS999KwaiFollowAdModel
- (id)validFeedsWithObjects:(id)feeds { return ks999_filterFeedList(%orig(feeds)); }
%end
%hook KS999KwaiLocalAdModel
- (id)validFeedsWithObjects:(id)feeds { return ks999_filterFeedList(%orig(feeds)); }
%end
%end

// 共享列表没有精选身份；仅按全局规则处理扁平数组。
%group KS999PageModelAdFilter
%hook KS999KwaiBasePageModel
- (void)updateModelOutput:(id)output {
    %orig(ks999_filterFeedList(output));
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
