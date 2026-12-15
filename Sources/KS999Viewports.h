#pragma once
#import "KS999Native.h"

@class KS999FeaturedCommentViewportClose, KS999FeaturedCommentBinding;

#ifdef __cplusplus
extern "C" {
#endif
BOOL ks999_installViewportHooks(void);
void ks999_requestViewportUpdate(KS999KwaiCubeBottomBar *bar);
void ks999_requestViewportForController(UIViewController *controller);
void ks999_requestFeaturedMediaUpdate(UIViewController *detail);
void ks999_finishFeaturedViewportLayout(UIViewController *controller);
// Capture a proven full viewport on open. Only the matching native close can reuse it.
KS999FeaturedCommentViewportClose *ks999_captureFeaturedCommentViewport(
    KS999FeaturedCommentBinding *binding, BOOL (^current)(void));
void ks999_finishFeaturedCommentViewportClose(KS999FeaturedCommentViewportClose *close);
void ks999_runMallRootLayout(id container, UIView *host, dispatch_block_t nativeLayout);
double ks999_mallBottomOffset(id page, double nativeOffset);
void ks999_runPlayerControlsLayout(id manager, dispatch_block_t nativeLayout);
UIEdgeInsets ks999_playerControlInsets(id context, UIEdgeInsets nativeInsets);
void ks999_updateAdPlayerControls(UIViewController *detail);
void ks999_restoreAdPlayerControls(UIViewController *detail);
#ifdef __cplusplus
}
#endif
