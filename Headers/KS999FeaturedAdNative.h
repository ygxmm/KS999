#pragma once
#import <Foundation/Foundation.h>

// 快手 14.10.40（10112）头文件与当前精选模型的原生 filter 回调均已核对。
@interface KS999KwaiFeaturedModelFilter : NSObject
+ (BOOL)featuredFilter:(id)feed;
@end

@interface NSObject (KS999FeaturedAdNative)
- (BOOL)kIsAd;
@end

FOUNDATION_EXPORT BOOL ks999_installFeaturedAdHooks(void);
