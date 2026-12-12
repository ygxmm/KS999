#pragma once

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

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

FOUNDATION_EXPORT NSString *const KS999AdFloatHiddenKey;
FOUNDATION_EXPORT NSNotificationName const KS999AdFloatPreferencesDidChangeNotification;
FOUNDATION_EXPORT BOOL ks999_isAdFloatHiddenEnabled(void);
FOUNDATION_EXPORT void ks999_setAdFloatHiddenEnabled(BOOL enabled);

// Independent, default-off home channel preference; reads never persist a default.
FOUNDATION_EXPORT NSString *const KS999HomeTopBarSimplifiedKey;
FOUNDATION_EXPORT NSNotificationName const KS999HomeTopBarPreferencesDidChangeNotification;
FOUNDATION_EXPORT BOOL ks999_isHomeTopBarSimplifiedEnabled(void);
FOUNDATION_EXPORT void ks999_setHomeTopBarSimplifiedEnabled(BOOL enabled);

FOUNDATION_EXPORT NSString *const KS999SplashAdRemovalKey;
FOUNDATION_EXPORT NSString *const KS999BottomBarTransparentKey;
FOUNDATION_EXPORT NSString *const KS999FeaturedAdFilterKey;
FOUNDATION_EXPORT NSString *const KS999CommentInputHiddenKey;
FOUNDATION_EXPORT NSString *const KS999HotEntryHiddenKey;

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
