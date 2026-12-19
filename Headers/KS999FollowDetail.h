#pragma once
#import "KS999ViewportNative.h"

FOUNDATION_EXPORT BOOL ks999_installFollowDetailHooks(void);
FOUNDATION_EXPORT void ks999_runFollowPhotoLayout(id photo, dispatch_block_t nativeLayout);
FOUNDATION_EXPORT id ks999_buildFollowPhotoConfig(id config, id viewModel, id (^nativeBuilder)(void));
FOUNDATION_EXPORT void ks999_updateFollowDetail(UIViewController *detail);
FOUNDATION_EXPORT void ks999_updateFollowBrowse(UIViewController *page);
FOUNDATION_EXPORT void ks999_restoreFollowBrowse(UIViewController *page);
FOUNDATION_EXPORT void ks999_refreshFollowDetails(void);
FOUNDATION_EXPORT void ks999_updateDetailInput(UIView *input, BOOL nativeColors, dispatch_block_t nativeUpdate);
FOUNDATION_EXPORT void ks999_updateDetailBottom(id component, BOOL nativeColors, dispatch_block_t nativeUpdate);
FOUNDATION_EXPORT void ks999_reconcileDetailShade(UIViewController *detail);
FOUNDATION_EXPORT void ks999_runDetailGradientLayout(id component, dispatch_block_t nativeLayout);
FOUNDATION_EXPORT void ks999_restoreDetailShades(void);

@class KS999KwaiDetailContext;
@interface KS999KwaiDetailContext : NSObject
@property (nonatomic, readonly) UIViewController *containerVC;
@property (nonatomic, readonly) KS999KwaiSlideLayout *layoutConfig;
@end
@interface KS999KwaiDetailComponentManager : NSObject
@property (nonatomic, readonly) KS999KwaiDetailContext *context;
@property (nonatomic, readonly) id delegate;
@property (nonatomic, readonly) NSArray *components;
@end
@interface KS999KwaiFollowFactory : NSObject
@property (nonatomic, readonly) id bottomViewComponent;
@property (nonatomic, readonly) KS999KwaiDetailContext *factoryContext;
@end
@interface KS999KwaiFollowBrowse : KS999KwaiSlideBrowse
@property (nonatomic, readonly) long long useIntent;
@property (nonatomic, readonly) long long bizType;
@property (nonatomic, readonly) KS999KwaiFollowFactory *containerFactory;
@property (nonatomic, readonly) KS999KwaiDetailContext *factoryContext;
@property (nonatomic, readonly) KS999KwaiDetailComponentManager *componentManager;
@end
@interface KS999KwaiFollowDetail : KS999KwaiFeaturedDetail
@property (nonatomic, readonly) id viewModel;
@property (nonatomic, readonly) KS999KwaiDetailComponentManager *componentManager;
@end
// 取自同版 KSSlideGradientComponent.h；运行态已核 _updateGradientViewHeight 的 v16@0:8。
@interface KS999KwaiDetailGradient : NSObject
@property (nonatomic, readonly) UIView *containerView;
@property (nonatomic, readonly) UIView *bottomGradientView;
- (void)_updateGradientViewHeight;
@end
@interface KS999KwaiPhotoComponent (KS999FollowGeometry)
@property (nonatomic, readonly) UIView *photoPagesView;
- (void)_resetComponentFrameForSimplifyAdaption;
@end
@interface KS999KwaiFollowDetail (KS999CommentGeometry)
@property (nonatomic, readonly) BOOL isInCommentVideoZoomingMode;
// Optional; verify B16@0:8 before dispatching on the current detail.
- (BOOL)kmpIsDragPlayProgress;
@end
@interface KS999KwaiVideoFeed (KS999OrdinaryMedia)
@property (nonatomic, readonly) BOOL isImage;
@property (nonatomic, readonly) BOOL isLivePhoto;
@end
@interface KS999KwaiFollowMediaInput : NSObject
@property (nonatomic) CGSize slideVCSize;
@property (nonatomic) double feedBottomBarHeight;
@property (nonatomic) BOOL isTransparentBottomBar;
@property (nonatomic) BOOL isFullScreenPhone;
@end
@interface KS999KwaiFollowPhotoHelper : NSObject
+ (id)photoLayoutConfigWith:(id)config andViewModel:(id)viewModel;
@end
@interface KS999KwaiDetailBottom : NSObject
@property (nonatomic, readonly) UIView *backgroundView;
@property (nonatomic, readonly) UIView *fakeInputView;
@property (nonatomic, readonly) UIView *displayView;
@property (nonatomic, readonly) UIView *containerView;
@property (nonatomic, readonly) KS999KwaiDetailContext *factoryContext;
@property (nonatomic, readonly) UIViewController *currentViewController;
@property (nonatomic, readonly) KS999KwaiFollowDetail *detailViewController;
@property (nonatomic, readonly) KS999KwaiVideoFeed *currentFeed;
@property (nonatomic, readonly) BOOL isShowingSlideCommentView;
- (UIColor *)_backgroundViewBackgroundColorForFeed:(id)feed;
@end
@interface KS999KwaiCommentInputContainer : UIView
@property (nonatomic, readonly) UIView *fakeView;
@end
@interface KS999KwaiCommentInput : UIView
@property (nonatomic, readonly) UIView *contentBackgroundView;
@property (nonatomic, readonly) UIView *underlineView;
@property (nonatomic, readonly) BOOL isCommentPanelScene;
@property (nonatomic, readonly) BOOL isVoiceInputState;
- (void)refreshBackgroundAndSeparatorColorsForTraitCollection:(UITraitCollection *)traits isVideoDarkStyle:(BOOL)dark;
@end
@interface NSObject (KS999FollowSelectors)
- (id)viewModel;
- (id)feed;
- (BOOL)kIsAd;
@end
