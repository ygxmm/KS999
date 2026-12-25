#pragma once
#import "KS999Native.h"

#ifdef __cplusplus
extern "C" {
#endif
void ks999_prepareBottomBarContrast(KS999KwaiCubeBottomBar *bar);
void ks999_updateBottomBarContrast(KS999KwaiCubeBottomBar *bar, BOOL eligible);
void ks999_refreshSettledTitles(KS999KwaiCubeBottomBar *bar);
#ifdef __cplusplus
}
#endif
