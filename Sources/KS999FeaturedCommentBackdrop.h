#pragma once
#import <UIKit/UIKit.h>

@class KS999KwaiFollowDetail, KS999KwaiSlideBrowse, KS999KwaiCubeRoot, KS999KwaiCubeBottomBar;
@class KS999KwaiFeaturedCell, KS999KwaiPhotoComponent, KS999KwaiSlideLayout;
// The color and viewport coordinators share the same weak identity snapshot.
@interface KS999FeaturedCommentBinding : NSObject
@property (nonatomic, weak) KS999KwaiFollowDetail *detail;
@property (nonatomic, weak) KS999KwaiSlideBrowse *selected;
@property (nonatomic, weak) KS999KwaiCubeRoot *root;
@property (nonatomic, weak) KS999KwaiCubeBottomBar *bar;
@property (nonatomic, weak) UIView *barParent;
@property (nonatomic, weak) UIView *rootView;
@property (nonatomic, weak) UIView *page;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic, weak) UIView *host;
@property (nonatomic, weak) UIView *hostParent;
@property (nonatomic, weak) UIView *media;
@property (nonatomic, weak) UIScrollView *table;
@property (nonatomic, weak) KS999KwaiFeaturedCell *cell;
@property (nonatomic, weak) KS999KwaiPhotoComponent *photo;
@property (nonatomic, weak) KS999KwaiSlideLayout *config;
@property (nonatomic, weak) id model;
@property (nonatomic, weak) id feed;
@property (nonatomic, weak) UIWindow *window;
@end

#ifdef __cplusplus
extern "C" {
#endif
void ks999_runFeaturedCommentTransition(UIViewController *detail, BOOL zooming, dispatch_block_t nativeUpdate);
void ks999_refreshFeaturedCommentBackdrops(void);
void ks999_retireFeaturedCommentBackdrop(UIViewController *controller);
#ifdef __cplusplus
}
#endif
