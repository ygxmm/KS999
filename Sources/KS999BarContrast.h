#pragma once
#import "KS999Native.h"

#ifdef __cplusplus
extern "C" {
#endif
void ks999_prepareBottomBarContrast(KS999KwaiCubeBottomBar *bar);
void ks999_updateBottomBarContrast(KS999KwaiCubeBottomBar *bar, BOOL eligible);
#ifdef __cplusplus
}
#endif
