#pragma once
#import "KS999Native.h"

FOUNDATION_EXPORT void ks999_updateCubeBottomBar(KS999KwaiCubeBottomBar *bar,
                                                  dispatch_block_t nativeUpdate);
FOUNDATION_EXPORT void ks999_refreshRootBottomBar(UIViewController *controller);
FOUNDATION_EXPORT void ks999_refreshCubeBottomBars(void);
