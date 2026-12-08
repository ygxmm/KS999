#pragma once
#import "KS999FollowDetail.h"
#import "KS999FeaturedAdNative.h"

/* 来自快手10112主程序头；只用已核定的独立启动宿主接口。 */
@interface KS999KwaiQuicksilver : UIViewController
@property (nonatomic, readonly) UIView *playerView;
@property (nonatomic, readonly) UIView *barView;
@property (nonatomic, readonly) KS999KwaiVideoFeed *feed;
@property (nonatomic, readonly) KS999KwaiSlideLayout *browseLayoutConfig;
@property (nonatomic, readonly) BOOL hasReturnToFeaturedNormally;
@property (nonatomic, readonly) BOOL hasFallbackToFeatured;
- (BOOL)shouldUseDuoLayoutRules;
- (BOOL)useDuoSingleImageLayout;
- (BOOL)shouldUseDuoPlayerLayout;
- (BOOL)duoUsesPadVideoPolicy;
- (id)createPhotoLayoutInfoBy:(id)feed;
- (void)setupBottomBar;
@end
@interface KS999KwaiSlideLayout (KS999QuicksilverConfig)
@property (nonatomic, readonly) CGSize slideVCSize;
@property (nonatomic, readonly) BOOL isTransparentBottomBar;
@end
