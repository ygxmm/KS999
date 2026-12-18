#pragma once
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif
FOUNDATION_EXPORT BOOL ks999_installVideoBackdropHooks(void);
FOUNDATION_EXPORT BOOL ks999_videoBackdropPrepare(UIView *container, BOOL hidden);
FOUNDATION_EXPORT void ks999_videoBackdropDidApply(UIView *container);
FOUNDATION_EXPORT void ks999_refreshVideoBackdrops(void);
#ifdef __cplusplus
}
#endif