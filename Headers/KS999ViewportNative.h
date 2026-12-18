#pragma once
#import "KS999Native.h"

// 来自快手 14.10.40 (10112) 的接口。运行时查类，避免链接私有类符号。
@interface NSObject (KS999ViewportSelectors)
- (UIViewController *)selectedVC;
- (id)cubePageConfig;
- (long long)cubePageId;
- (NSString *)cubePageSubId;
- (id)mallBridge;
- (id)page;
- (UIViewController *)nexVC;
- (id)pageContainer;
- (id)nexFramePage;
- (UIViewController *)nexFrameViewController;
- (void)p_layoutRootForHost:(UIView *)host;
- (UIView *)containerView;
- (id)context;
- (id)layoutManager;
- (id)layoutActor;
- (id)actorManager;
- (id)mostBottomLayoutGuide;
- (id)layoutElement;
- (UIView *)view;
- (BOOL)isVideoZoomingModeUsed;
- (NSArray<UIView *> *)cellsOnTableView;
- (UIEdgeInsets)superInsets;
- (void)iterateToUpdateViewFrames;
- (void)updateLayoutWithItems:(id)items majorDirection:(unsigned long long)direction mapTable:(id)mapTable;
- (id)mortiseController;
- (UIViewController *)viewController;
- (UICollectionView *)collectionView;
- (UICollectionView *)feedCollectionView;
- (id)mortiseVCConfig;
- (BOOL)adjustCollectionViewHeightForBottomBar;
- (double)useCustomHeightForCollectionView;
- (UIViewController *)rnVC;
- (UIView *)rootViewOfContainer;
- (UIView *)flatList;
- (UIScrollView *)observerRefreshScrollView;
- (UIScrollView *)scrollView;
@end

@interface KS999KwaiSlideLayout : NSObject
@property (nonatomic) CGSize browseVCSize;
@property (nonatomic, readonly) double bottomTabBarHeight;
@property (nonatomic, readonly) BOOL padSolidBottomBar;
@end

@interface KS999KwaiSlideBrowse : UIViewController
@property (nonatomic, readonly) KS999KwaiSlideLayout *layoutConfig;
@property (nonatomic, readonly) UIScrollView *tableView;
@property (nonatomic, readonly) BOOL updatingBrowseLayout;
@property (nonatomic, readonly) BOOL usesResizableBrowseLayout;
- (void)updateFrameForTransitionToSize:(CGSize)size;
@end

@interface KS999KwaiFeaturedTable : UIScrollView
@property (nonatomic, readonly) unsigned long long currentIndex;
@property (nonatomic, readonly) BOOL isRepositioning;
@property (nonatomic, readonly) BOOL isFastAnimation;
@property (nonatomic, readonly) BOOL isDispatchingLifeCycle;
@end

@interface KS999KwaiFeaturedCell : UIView
@property (nonatomic, readonly) unsigned long long index;
@property (nonatomic, readonly) id grootViewItem;
@end

@interface KS999KwaiFeaturedItem : NSObject
@property (nonatomic, readonly) KS999KwaiSlideLayout *layoutConfig;
@end

@interface KS999KwaiPhotoLayout : NSObject
@property (nonatomic, readonly) CGSize viewportContainerSize;
@property (nonatomic, readonly) CGRect photoComponentFrame;
@property (nonatomic, readonly) BOOL isFullScreenAdapted;
@end

@interface KS999KwaiVideoFeed : NSObject
@property (nonatomic, readonly) BOOL isVideo;
@property (nonatomic, readonly) BOOL isImage;
@property (nonatomic, readonly) BOOL isLivePhoto;
@property (nonatomic, readonly) BOOL isPanoramicVideo;
@end

@interface KS999KwaiPhotoComponent : NSObject
@property (nonatomic, readonly) KS999KwaiPhotoLayout *photoLayoutInfo;
@property (nonatomic, readonly) UIView *playerView;
@property (nonatomic, readonly) UIViewController *feedDetailViewController;
@property (nonatomic, readonly) KS999KwaiVideoFeed *feed;
- (BOOL)useSimplifyAdapt;
- (BOOL)useDuoContentLayout;
- (BOOL)useAdPhotoLayout;
- (BOOL)useProfileStateLayout;
- (void)resetComponentFrame;
@end

@interface KS999KwaiFeaturedDetail : UIViewController
@property (nonatomic, readonly) KS999KwaiSlideLayout *layoutConfig;
@property (nonatomic, readonly) KS999KwaiPhotoComponent *photoComponent;
@property (nonatomic, readonly) BOOL updatingContentLayout;
@property (nonatomic, readonly) BOOL isInZoomInCleanScreenMode;
// Optional speed-state getter; use only after an exact B16@0:8 ABI check.
- (BOOL)kmpIsBeginLongPressSpeed;
// Optional early-close entry, verified on 10118 as v20@0:8B16.
- (void)setIsVideoZoomingModeUsed:(BOOL)zooming;
@end
