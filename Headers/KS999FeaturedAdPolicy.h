#pragma once
#include <stdbool.h>

// 只在原生准入通过后追加广告否决；关闭、不认识的卡片及非广告完全透传。
static inline bool ks999_featuredFeedAllowed(bool nativeAllowed, bool enabled, bool knownFeed, bool isAd) {
    return nativeAllowed && !(enabled && knownFeed && isAd);
}
