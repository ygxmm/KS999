#pragma once

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#include "KS999LiveFilterPolicy.h"

FOUNDATION_EXPORT NSString *const KS999PublishTimeEnabledKey;
FOUNDATION_EXPORT NSString *const KS999PublishTimeColorKey;
FOUNDATION_EXPORT NSNotificationName const KS999PublishTimePreferencesDidChangeNotification;
// Independent default-off preference. Missing/invalid colors read white at alpha .85,
// without writing defaults. Valid setters persist before notifying on the main queue.
FOUNDATION_EXPORT BOOL ks999_isPublishTimeEnabled(void);
FOUNDATION_EXPORT void ks999_setPublishTimeEnabled(BOOL enabled);
FOUNDATION_EXPORT UIColor *ks999_publishTimeColor(void);
FOUNDATION_EXPORT void ks999_setPublishTimeColor(UIColor *color);
// Read-only canonical #RRGGBBAA snapshot (default #FFFFFFD9).
FOUNDATION_EXPORT NSString *ks999_publishTimeColorHex(void);
// Pure parser: optional #, 6/8 ASCII hex digits, surrounding whitespace;
// 6 digits imply FF alpha. Invalid input returns nil and never changes preferences.
FOUNDATION_EXPORT UIColor *ks999_publishTimeColorForHex(NSString *text);
// Same persistence/notification path as the UIColor setter. Invalid input returns NO.
FOUNDATION_EXPORT BOOL ks999_setPublishTimeColorHex(NSString *text);

// Featured feed only. Zero disables the limit. Parsing does not write preferences.
FOUNDATION_EXPORT NSString *const KS999FeaturedVideoDaysKey;
FOUNDATION_EXPORT NSUInteger ks999_featuredVideoDays(void);
FOUNDATION_EXPORT BOOL ks999_parseFeaturedVideoDays(NSString *text, NSUInteger *outDays);
FOUNDATION_EXPORT BOOL ks999_setFeaturedVideoDays(NSUInteger days);

// Two switch rows share one persisted scope. Missing or invalid values are off.
FOUNDATION_EXPORT NSString *const KS999LiveFilterModeKey;
FOUNDATION_EXPORT KS999FilterScope ks999_liveFilterMode(void);
FOUNDATION_EXPORT BOOL ks999_setLiveFilterMode(KS999FilterScope mode);
FOUNDATION_EXPORT NSString *const KS999AIFilterModeKey;
FOUNDATION_EXPORT KS999FilterScope ks999_aiFilterMode(void);
FOUNDATION_EXPORT BOOL ks999_setAIFilterMode(KS999FilterScope mode);

FOUNDATION_EXPORT NSString *const KS999AdFloatHiddenKey;
FOUNDATION_EXPORT NSNotificationName const KS999AdFloatPreferencesDidChangeNotification;
FOUNDATION_EXPORT BOOL ks999_isAdFloatHiddenEnabled(void);
FOUNDATION_EXPORT void ks999_setAdFloatHiddenEnabled(BOOL enabled);

// Independent default-off preference. Missing keys read false; opening settings does not write defaults.
FOUNDATION_EXPORT NSString *const KS999AutoScrollNextEnabledKey;
FOUNDATION_EXPORT BOOL ks999_isAutoScrollNextEnabled(void);
FOUNDATION_EXPORT void ks999_setAutoScrollNextEnabled(BOOL enabled);

// Independent default-off preference. Reads never persist defaults. Changing this
// setting only configures the next cold start; it never changes current playback.
FOUNDATION_EXPORT NSString *const KS999StartupMuteEnabledKey;
FOUNDATION_EXPORT BOOL ks999_isStartupMuteEnabled(void);
FOUNDATION_EXPORT void ks999_setStartupMuteEnabled(BOOL enabled);

// Default off. The next native caption generation reads this preference.
FOUNDATION_EXPORT NSString *const KS999CaptionCleanupKey;
FOUNDATION_EXPORT BOOL ks999_isCaptionCleanupEnabled(void);
FOUNDATION_EXPORT void ks999_setCaptionCleanupEnabled(BOOL enabled);

FOUNDATION_EXPORT NSString *const KS999SplashAdRemovalKey;
FOUNDATION_EXPORT NSString *const KS999BottomBarTransparentKey;
FOUNDATION_EXPORT NSString *const KS999FeaturedAdFilterKey;
FOUNDATION_EXPORT NSString *const KS999CommentInputHiddenKey;
FOUNDATION_EXPORT NSString *const KS999HotEntryHiddenKey;
FOUNDATION_EXPORT NSString *const KS999CommercialPromotionHiddenKey;
FOUNDATION_EXPORT NSString *const KS999ShareSaveEnabledKey;
FOUNDATION_EXPORT NSNotificationName const KS999ShareSaveDidChangeNotification;

FOUNDATION_EXPORT BOOL ks999_isSplashAdRemovalEnabled(void);
FOUNDATION_EXPORT void ks999_setSplashAdRemovalEnabled(BOOL enabled);
FOUNDATION_EXPORT BOOL ks999_isBottomBarTransparentEnabled(void);
FOUNDATION_EXPORT void ks999_setBottomBarTransparentEnabled(BOOL enabled);
FOUNDATION_EXPORT BOOL ks999_isFeaturedAdFilterEnabled(void);
FOUNDATION_EXPORT void ks999_setFeaturedAdFilterEnabled(BOOL enabled);
FOUNDATION_EXPORT BOOL ks999_isCommentInputHiddenEnabled(void);
FOUNDATION_EXPORT void ks999_setCommentInputHiddenEnabled(BOOL enabled);
FOUNDATION_EXPORT BOOL ks999_isHotEntryHiddenEnabled(void);
FOUNDATION_EXPORT void ks999_setHotEntryHiddenEnabled(BOOL enabled);
FOUNDATION_EXPORT BOOL ks999_isCommercialPromotionHiddenEnabled(void);
FOUNDATION_EXPORT void ks999_setCommercialPromotionHiddenEnabled(BOOL enabled);
FOUNDATION_EXPORT BOOL ks999_isShareSaveEnabled(void);
FOUNDATION_EXPORT void ks999_setShareSaveEnabled(BOOL enabled);
