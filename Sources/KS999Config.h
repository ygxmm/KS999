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
