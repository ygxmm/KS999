#import "KS999Config.h"
#include <stdatomic.h>

NSString *const KS999SplashAdRemovalKey = @"com.ygxmm.ks999.remove_splash_ads";
NSString *const KS999BottomBarTransparentKey = @"com.ygxmm.ks999.bottom_bar_transparent";
NSString *const KS999FeaturedAdFilterKey = @"com.ygxmm.ks999.filter_featured_ads";
NSString *const KS999CommentInputHiddenKey = @"com.ygxmm.ks999.hide_comment_input_bar";
static dispatch_once_t ks999_bottomBarPreferenceOnce;
static atomic_bool ks999_bottomBarPreferenceCache;
static dispatch_once_t ks999_featuredAdFilterPreferenceOnce;
static atomic_bool ks999_featuredAdFilterPreferenceCache;
static dispatch_once_t ks999_commentInputHiddenPreferenceOnce;
static atomic_bool ks999_commentInputHiddenPreferenceCache;

static void ks999_loadBottomBarPreference(void) {
    dispatch_once(&ks999_bottomBarPreferenceOnce, ^{
        BOOL enabled = [NSUserDefaults.standardUserDefaults boolForKey:KS999BottomBarTransparentKey];
        atomic_store(&ks999_bottomBarPreferenceCache, enabled);
    });
}

static void ks999_loadFeaturedAdFilterPreference(void) {
    dispatch_once(&ks999_featuredAdFilterPreferenceOnce, ^{
        BOOL enabled = [NSUserDefaults.standardUserDefaults boolForKey:KS999FeaturedAdFilterKey];
        atomic_store(&ks999_featuredAdFilterPreferenceCache, enabled);
    });
}

BOOL ks999_isSplashAdRemovalEnabled(void) {
    // An absent preference is false, so upgrades never enable ad removal implicitly.
    return [NSUserDefaults.standardUserDefaults boolForKey:KS999SplashAdRemovalKey];
}

void ks999_setSplashAdRemovalEnabled(BOOL enabled) {
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:KS999SplashAdRemovalKey];
}

BOOL ks999_isBottomBarTransparentEnabled(void) {
    ks999_loadBottomBarPreference();
    return atomic_load(&ks999_bottomBarPreferenceCache);
}

void ks999_setBottomBarTransparentEnabled(BOOL enabled) {
    ks999_loadBottomBarPreference();
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:KS999BottomBarTransparentKey];
    atomic_store(&ks999_bottomBarPreferenceCache, enabled);
}

BOOL ks999_isFeaturedAdFilterEnabled(void) {
    ks999_loadFeaturedAdFilterPreference();
    return atomic_load(&ks999_featuredAdFilterPreferenceCache);
}

void ks999_setFeaturedAdFilterEnabled(BOOL enabled) {
    ks999_loadFeaturedAdFilterPreference();
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:KS999FeaturedAdFilterKey];
    atomic_store(&ks999_featuredAdFilterPreferenceCache, enabled);
}

static void ks999_loadCommentInputHiddenPreference(void) {
    dispatch_once(&ks999_commentInputHiddenPreferenceOnce, ^{
        // An absent key reads false; opening settings must not persist a default.
        BOOL enabled = [NSUserDefaults.standardUserDefaults boolForKey:KS999CommentInputHiddenKey];
        atomic_store(&ks999_commentInputHiddenPreferenceCache, enabled);
    });
}

BOOL ks999_isCommentInputHiddenEnabled(void) {
    ks999_loadCommentInputHiddenPreference();
    return atomic_load(&ks999_commentInputHiddenPreferenceCache);
}

void ks999_setCommentInputHiddenEnabled(BOOL enabled) {
    ks999_loadCommentInputHiddenPreference();
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:KS999CommentInputHiddenKey];
    atomic_store(&ks999_commentInputHiddenPreferenceCache, enabled);
}
