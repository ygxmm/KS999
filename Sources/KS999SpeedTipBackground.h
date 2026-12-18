#pragma once
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
FOUNDATION_EXPORT BOOL ks999_installSpeedTipBackgroundHooks(void);
FOUNDATION_EXPORT BOOL ks999_speedTipPrepareNativeBackground(UIView *tip, UIColor *requested, UIColor **replacement);
FOUNDATION_EXPORT void ks999_speedTipDidRedirectNativeBackground(UIView *tip);
FOUNDATION_EXPORT BOOL ks999_speedTipBeginShow(UIView *tip, UIView *host);
FOUNDATION_EXPORT void ks999_speedTipFinishShow(UIView *tip, UIView *host, BOOL began, BOOL nativeCompleted);
FOUNDATION_EXPORT void ks999_speedTipDidMoveToWindow(UIView *tip);
FOUNDATION_EXPORT void ks999_refreshSpeedTipBackgrounds(void);
#ifdef __cplusplus
}
#endif
