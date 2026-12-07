#pragma once
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
BOOL ks999_installLivePreviewHooks(void);
CGFloat ks999_livePreviewViewportExtensionForHost(UIView *host);
void ks999_updateLivePreviewControls(UIViewController *preview);
void ks999_restoreLivePreviewControls(UIViewController *preview);
void ks999_refreshLivePreviewControls(void);
void ks999_runLivePreviewLayout(id layout, dispatch_block_t nativeLayout);
#ifdef __cplusplus
}
#endif

@interface NSObject (KS999LivePreviewSelectors)
- (id)itemDelegate;
- (id)itemFeedInfo;
- (id)liveFeed;
- (BOOL)isSmallScreenBrowsing;
- (BOOL)isModeTypePreview;
- (BOOL)isDetailLive;
- (UIViewController *)feedLiveViewController;
@end

// 快手 14.10.40（10112）的直播预览控件布局，不包括直播渲染器。
@interface KS999KwaiLivePreview : UIViewController
@property (nonatomic, readonly) id layout;
@property (nonatomic, readonly) UIView *removableContainerView;
@end

@interface KS999KwaiLivePreviewV2Layout : NSObject
@property (nonatomic, readonly) UIView *container;
@property (nonatomic, readonly) UIView *innerContentView;
@property (nonatomic, readonly) UIView *bottomContainerView;
@property (nonatomic, readonly) UIView *realContentView;
- (void)layoutWithAnimation;
@end
