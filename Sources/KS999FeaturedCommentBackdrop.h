#pragma once
#import <UIKit/UIKit.h>
#ifdef __cplusplus
extern "C" {
#endif
void ks999_runFeaturedCommentTransition(UIViewController *detail, BOOL zooming, dispatch_block_t nativeUpdate);
void ks999_refreshFeaturedCommentBackdrops(void);
void ks999_retireFeaturedCommentBackdrop(UIViewController *controller);
#ifdef __cplusplus
}
#endif
