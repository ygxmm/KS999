#import "KS999Config.h"
#include <stdatomic.h>
#import <math.h>

NSString *const KS999PublishTimeEnabledKey = @"com.ygxmm.ks999.show_publish_time";
NSString *const KS999PublishTimeColorKey = @"com.ygxmm.ks999.publish_time_color";
NSNotificationName const KS999PublishTimePreferencesDidChangeNotification = @"com.ygxmm.ks999.publish_time_preferences_changed";

// All new preference loads, writes and immutable UIColor snapshots share this lock.
// Never post while locked: observers may synchronously read the current snapshot.
static NSObject *ks999_publishTimePreferenceLock(void) {
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    return lock;
}
static BOOL ks999_publishTimePreferencesLoaded;
static BOOL ks999_publishTimeEnabledCache;
static UIColor *ks999_publishTimeColorCache;

static BOOL ks999_publishTimeFiniteRGBA(UIColor *color, CGFloat rgba[4]) {
    if (![color isKindOfClass:UIColor.class]) return NO;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![color getRed:&r green:&g blue:&b alpha:&a]) {
        CGFloat white = 0;
        if (![color getWhite:&white alpha:&a]) return NO; // Pattern/unsupported colors.
        r = g = b = white;
    }
    if (!isfinite(r) || !isfinite(g) || !isfinite(b) || !isfinite(a) ||
        r < 0 || r > 1 || g < 0 || g > 1 || b < 0 || b > 1 || a < 0 || a > 1) return NO;
    rgba[0] = r; rgba[1] = g; rgba[2] = b; rgba[3] = a;
    return YES;
}

static NSString *ks999_publishTimeHex(UIColor *color) {
    CGFloat rgba[4];
    if (!ks999_publishTimeFiniteRGBA(color, rgba)) return nil;
    return [NSString stringWithFormat:@"#%02X%02X%02X%02X",
        (unsigned int)lround(rgba[0] * 255), (unsigned int)lround(rgba[1] * 255),
        (unsigned int)lround(rgba[2] * 255), (unsigned int)lround(rgba[3] * 255)];
}

static UIColor *ks999_publishTimeColorFromHex(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] != 9 ||
        [value characterAtIndex:0] != '#') return nil;
    unsigned int packed = 0;
    for (NSUInteger index = 1; index < 9; index++) {
        unichar c = [value characterAtIndex:index];
        unsigned int digit;
        if (c >= '0' && c <= '9') digit = c - '0';
        else if (c >= 'A' && c <= 'F') digit = c - 'A' + 10;
        else if (c >= 'a' && c <= 'f') digit = c - 'a' + 10;
        else return nil; // No scanner prefix/whitespace/partial-parse acceptance.
        packed = (packed << 4) | digit;
    }
    return [UIColor colorWithRed:((packed >> 24) & 255) / 255.0
                          green:((packed >> 16) & 255) / 255.0
                           blue:((packed >> 8) & 255) / 255.0 alpha:(packed & 255) / 255.0];
}

// Caller holds ks999_publishTimePreferenceLock. Reads never persist defaults.
static void ks999_loadPublishTimePreferencesLocked(void) {
    if (ks999_publishTimePreferencesLoaded) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    ks999_publishTimeEnabledCache = [defaults boolForKey:KS999PublishTimeEnabledKey];
    ks999_publishTimeColorCache = ks999_publishTimeColorFromHex([defaults objectForKey:KS999PublishTimeColorKey])
        ?: [UIColor colorWithWhite:1 alpha:.85];
    ks999_publishTimePreferencesLoaded = YES;
}

static void ks999_notifyPublishTimePreferencesChanged(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:KS999PublishTimePreferencesDidChangeNotification object:nil];
    });
}

BOOL ks999_isPublishTimeEnabled(void) {
    @synchronized (ks999_publishTimePreferenceLock()) {
        ks999_loadPublishTimePreferencesLocked();
        return ks999_publishTimeEnabledCache;
    }
}

void ks999_setPublishTimeEnabled(BOOL enabled) {
    @synchronized (ks999_publishTimePreferenceLock()) {
        ks999_loadPublishTimePreferencesLocked();
        [NSUserDefaults.standardUserDefaults setBool:enabled forKey:KS999PublishTimeEnabledKey];
        ks999_publishTimeEnabledCache = enabled;
    }
    ks999_notifyPublishTimePreferencesChanged();
}

UIColor *ks999_publishTimeColor(void) {
    @synchronized (ks999_publishTimePreferenceLock()) {
        ks999_loadPublishTimePreferencesLocked();
        return ks999_publishTimeColorCache;
    }
}

void ks999_setPublishTimeColor(UIColor *color) {
    NSString *hex = ks999_publishTimeHex(color);
    if (!hex) return; // Invalid input must not erase the last valid preference or notify.
    UIColor *canonicalColor = ks999_publishTimeColorFromHex(hex);
    if (!canonicalColor) return;
    @synchronized (ks999_publishTimePreferenceLock()) {
        ks999_loadPublishTimePreferencesLocked();
        [NSUserDefaults.standardUserDefaults setObject:hex forKey:KS999PublishTimeColorKey];
        ks999_publishTimeColorCache = canonicalColor;
    }
    ks999_notifyPublishTimePreferencesChanged();
}

NSString *const KS999SplashAdRemovalKey = @"com.ygxmm.ks999.remove_splash_ads";
NSString *const KS999BottomBarTransparentKey = @"com.ygxmm.ks999.bottom_bar_transparent";
NSString *const KS999FeaturedAdFilterKey = @"com.ygxmm.ks999.filter_featured_ads";
NSString *const KS999CommentInputHiddenKey = @"com.ygxmm.ks999.hide_comment_input_bar";
NSString *const KS999HotEntryHiddenKey = @"com.ygxmm.ks999.hide_hot_entry";
static dispatch_once_t ks999_hotEntryHiddenPreferenceOnce;
static atomic_bool ks999_hotEntryHiddenPreferenceCache;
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

static void ks999_loadHotEntryHiddenPreference(void) {
    dispatch_once(&ks999_hotEntryHiddenPreferenceOnce, ^{
        // Missing key is false; reads and opening settings never persist a default.
        BOOL enabled = [NSUserDefaults.standardUserDefaults boolForKey:KS999HotEntryHiddenKey];
        atomic_store(&ks999_hotEntryHiddenPreferenceCache, enabled);
    });
}

BOOL ks999_isHotEntryHiddenEnabled(void) {
    ks999_loadHotEntryHiddenPreference();
    return atomic_load(&ks999_hotEntryHiddenPreferenceCache);
}

void ks999_setHotEntryHiddenEnabled(BOOL enabled) {
    ks999_loadHotEntryHiddenPreference();
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:KS999HotEntryHiddenKey];
    atomic_store(&ks999_hotEntryHiddenPreferenceCache, enabled);
}
