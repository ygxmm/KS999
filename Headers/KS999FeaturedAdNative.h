#pragma once
#import <Foundation/Foundation.h>

// 快手14.10.40(10112)的三种列表准入声明；当前精选调用链另有运行证据。
@interface KS999KwaiFeaturedModelFilter : NSObject
+ (BOOL)featuredFilter:(id)feed;
+ (BOOL)thanosFilter:(id)feed;
+ (BOOL)followSlideFilter:(id)feed;
@end

@interface KS999KwaiBrowseAdListFilter : NSObject
- (id)filterOutput:(id)output;
@end
@interface KS999KwaiProfileAdModel : NSObject
- (id)filterFeeds:(id)feeds;
@end
@interface KS999KwaiFollowAdModel : NSObject
- (id)validFeedsWithObjects:(id)feeds;
@end
@interface KS999KwaiLocalAdModel : NSObject
- (id)validFeedsWithObjects:(id)feeds;
@end

@interface NSObject (KS999FeaturedAdNative)
- (BOOL)kIsAd;
@end

FOUNDATION_EXPORT BOOL ks999_installFeaturedAdHooks(void);
