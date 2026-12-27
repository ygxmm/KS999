#import "KS999Config.h"
#include "KS999TimeColorCode.h"
#include "KS999FeaturedVideoPolicy.h"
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
static NSString *ks999_publishTimeColorHexCache;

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

// This is the only NSString-to-RGBA parser; it never touches preferences.
static BOOL ks999_parsePublishTimeColor(id value, KS999TimeColorCode *parsed) {
    if (![value isKindOfClass:NSString.class]) return NO;
    NSString *trimmed = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length < 6 || trimmed.length > 9) return NO;
    NSData *ascii = [trimmed dataUsingEncoding:NSASCIIStringEncoding allowLossyConversion:NO];
    if (!ascii) return NO;
    return ks999_timeColorCodeParse(ascii.bytes, ascii.length, parsed) ? YES : NO;
}

static UIColor *ks999_colorForTimeColorCode(const KS999TimeColorCode *parsed) {
    return [UIColor colorWithRed:parsed->rgba[0] / 255.0
                          green:parsed->rgba[1] / 255.0
                           blue:parsed->rgba[2] / 255.0 alpha:parsed->rgba[3] / 255.0];
}

UIColor *ks999_publishTimeColorForHex(NSString *text) {
    KS999TimeColorCode parsed;
    if (!ks999_parsePublishTimeColor(text, &parsed)) return nil;
    return ks999_colorForTimeColorCode(&parsed);
}

// Caller holds ks999_publishTimePreferenceLock. Reads never persist defaults.
static void ks999_loadPublishTimePreferencesLocked(void) {
    if (ks999_publishTimePreferencesLoaded) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    ks999_publishTimeEnabledCache = [defaults boolForKey:KS999PublishTimeEnabledKey];
    KS999TimeColorCode parsed;
    if (!ks999_parsePublishTimeColor([defaults objectForKey:KS999PublishTimeColorKey], &parsed)) {
        ks999_timeColorCodeParse("#FFFFFFD9", 9, &parsed);
    }
    ks999_publishTimeColorHexCache = [NSString stringWithUTF8String:parsed.hex];
    ks999_publishTimeColorCache = ks999_colorForTimeColorCode(&parsed);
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

NSString *ks999_publishTimeColorHex(void) {
    @synchronized (ks999_publishTimePreferenceLock()) {
        ks999_loadPublishTimePreferencesLocked();
        return ks999_publishTimeColorHexCache;
    }
}

// The sole color commit path: persist and publish matching snapshots under lock,
// then enqueue the notification only after releasing it. Never change the enable key.
static BOOL ks999_commitPublishTimeColor(const KS999TimeColorCode *parsed) {
    NSString *hex = [NSString stringWithUTF8String:parsed->hex];
    UIColor *canonicalColor = ks999_colorForTimeColorCode(parsed);
    @synchronized (ks999_publishTimePreferenceLock()) {
        ks999_loadPublishTimePreferencesLocked();
        [NSUserDefaults.standardUserDefaults setObject:hex forKey:KS999PublishTimeColorKey];
        ks999_publishTimeColorHexCache = hex;
        ks999_publishTimeColorCache = canonicalColor;
    }
    ks999_notifyPublishTimePreferencesChanged();
    return YES;
}

BOOL ks999_setPublishTimeColorHex(NSString *text) {
    KS999TimeColorCode parsed;
    if (!ks999_parsePublishTimeColor(text, &parsed)) return NO;
    return ks999_commitPublishTimeColor(&parsed);
}

void ks999_setPublishTimeColor(UIColor *color) {
    NSString *hex = ks999_publishTimeHex(color);
    if (!hex) return; // Invalid UIColor must not erase the last valid preference or notify.
    ks999_setPublishTimeColorHex(hex);
}

NSString *const KS999FeaturedVideoDaysKey = @"com.ygxmm.ks999.featured_video_days";
static atomic_uint ks999_featuredDaysCache;

BOOL ks999_parseFeaturedVideoDays(NSString *text, NSUInteger *outDays) {
    if (!outDays || ![text isKindOfClass:NSString.class]) return NO;
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSData *data = [trimmed dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO];
    uint32_t days;
    if (!ks999_parseFeaturedDaysBytes(data.bytes, data.length, &days)) return NO;
    *outDays = days;
    return YES;
}

static BOOL ks999_readFeaturedDays(NSUserDefaults *defaults, uint32_t *days) {
    id value = [defaults objectForKey:KS999FeaturedVideoDaysKey];
    if (![value isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return NO;
    double number = [value doubleValue];
    if (!isfinite(number) || number < 0 || number > INT32_MAX || trunc(number) != number) return NO;
    *days = (uint32_t)number;
    return YES;
}

// Feed callbacks may run on background queues. Initialize once, then only read the snapshot.
NSUInteger ks999_featuredVideoDays(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        uint32_t saved = 0;
        ks999_readFeaturedDays(NSUserDefaults.standardUserDefaults, &saved);
        atomic_store(&ks999_featuredDaysCache, saved);
    });
    return atomic_load(&ks999_featuredDaysCache);
}

BOOL ks999_setFeaturedVideoDays(NSUInteger days) {
    if (!NSThread.isMainThread || days > INT32_MAX) return NO;
    (void)ks999_featuredVideoDays(); // Finish a concurrent first read before publishing.
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setInteger:(NSInteger)days forKey:KS999FeaturedVideoDaysKey];
    uint32_t saved;
    if (!ks999_readFeaturedDays(defaults, &saved) || saved != days) return NO;
    atomic_store(&ks999_featuredDaysCache, saved);
    return YES;
}

NSString *const KS999LiveFilterModeKey = @"com.ygxmm.ks999.live_filter_mode";
NSString *const KS999AIFilterModeKey = @"com.ygxmm.ks999.ai_filter_mode";
static atomic_int ks999_aiModeCache;
static atomic_int ks999_liveModeCache;

static KS999FilterScope ks999_readScope(NSUserDefaults *defaults, NSString *key) {
    id value = [defaults objectForKey:key];
    if (![value isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) return KS999FilterOff;
    double number = [value doubleValue];
    if (number == KS999FilterFeatured) return KS999FilterFeatured;
    if (number == KS999FilterAll) return KS999FilterAll;
    return KS999FilterOff;
}

static BOOL ks999_saveScope(NSUserDefaults *defaults, NSString *key, atomic_int *cache, KS999FilterScope mode) {
    [defaults setInteger:(NSInteger)mode forKey:key];
    KS999FilterScope saved = ks999_readScope(defaults, key);
    atomic_store(cache, saved);
    return saved == mode;
}

KS999FilterScope ks999_liveFilterMode(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        atomic_store(&ks999_liveModeCache, ks999_readScope(NSUserDefaults.standardUserDefaults, KS999LiveFilterModeKey));
    });
    return (KS999FilterScope)atomic_load(&ks999_liveModeCache);
}

BOOL ks999_setLiveFilterMode(KS999FilterScope mode) {
    if (!NSThread.isMainThread || (mode != KS999FilterOff &&
        mode != KS999FilterFeatured && mode != KS999FilterAll)) return NO;
    if (ks999_liveFilterMode() == mode) return YES;
    return ks999_saveScope(NSUserDefaults.standardUserDefaults, KS999LiveFilterModeKey, &ks999_liveModeCache, mode);
}

KS999FilterScope ks999_aiFilterMode(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        atomic_store(&ks999_aiModeCache, ks999_readScope(NSUserDefaults.standardUserDefaults, KS999AIFilterModeKey));
    });
    return (KS999FilterScope)atomic_load(&ks999_aiModeCache);
}

BOOL ks999_setAIFilterMode(KS999FilterScope mode) {
    if (!NSThread.isMainThread || (mode != KS999FilterOff &&
        mode != KS999FilterFeatured && mode != KS999FilterAll)) return NO;
    if (ks999_aiFilterMode() == mode) return YES;
    return ks999_saveScope(NSUserDefaults.standardUserDefaults, KS999AIFilterModeKey, &ks999_aiModeCache, mode);
}

NSString *const KS999AdFloatHiddenKey = @"com.ygxmm.ks999.hide_ad_float";
NSNotificationName const KS999AdFloatPreferencesDidChangeNotification = @"com.ygxmm.ks999.ad_float_preferences_changed";
static dispatch_once_t ks999_adFloatPreferenceOnce;
static atomic_bool ks999_adFloatPreferenceCache;

static void ks999_loadAdFloatPreference(void) {
    dispatch_once(&ks999_adFloatPreferenceOnce, ^{
        // Missing preference is off. Opening settings must not write defaults.
        atomic_store(&ks999_adFloatPreferenceCache,
            [NSUserDefaults.standardUserDefaults boolForKey:KS999AdFloatHiddenKey]);
    });
}
BOOL ks999_isAdFloatHiddenEnabled(void) {
    ks999_loadAdFloatPreference();
    return atomic_load(&ks999_adFloatPreferenceCache);
}
void ks999_setAdFloatHiddenEnabled(BOOL enabled) {
    ks999_loadAdFloatPreference();
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:KS999AdFloatHiddenKey];
    atomic_store(&ks999_adFloatPreferenceCache, enabled);
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:KS999AdFloatPreferencesDidChangeNotification object:nil];
    });
}

NSString *const KS999CommercialPromotionHiddenKey = @"com.ygxmm.ks999.hide_commercial_promotion";
static dispatch_once_t ks999_commercialPromotionHiddenPreferenceOnce;
static atomic_bool ks999_commercialPromotionHiddenPreferenceCache;

static void ks999_loadCommercialPromotionHiddenPreference(void) {
    dispatch_once(&ks999_commercialPromotionHiddenPreferenceOnce, ^{
        // Missing preference is off. Reading the setting never writes a default.
        BOOL enabled = [NSUserDefaults.standardUserDefaults boolForKey:KS999CommercialPromotionHiddenKey];
        atomic_store(&ks999_commercialPromotionHiddenPreferenceCache, enabled);
    });
}

BOOL ks999_isCommercialPromotionHiddenEnabled(void) {
    ks999_loadCommercialPromotionHiddenPreference();
    return atomic_load(&ks999_commercialPromotionHiddenPreferenceCache);
}

void ks999_setCommercialPromotionHiddenEnabled(BOOL enabled) {
    ks999_loadCommercialPromotionHiddenPreference();
    // Persist first; publish the matching snapshot only after the write.
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:KS999CommercialPromotionHiddenKey];
    atomic_store(&ks999_commercialPromotionHiddenPreferenceCache, enabled);
}

NSString *const KS999ShareSaveEnabledKey = @"com.ygxmm.ks999.share_save_original";
NSNotificationName const KS999ShareSaveDidChangeNotification = @"com.ygxmm.ks999.share_save_changed";

BOOL ks999_isShareSaveEnabled(void) {
    // Missing preference is false; reading settings never persists a default.
    return [NSUserDefaults.standardUserDefaults boolForKey:KS999ShareSaveEnabledKey];
}

void ks999_setShareSaveEnabled(BOOL enabled) {
    // Keep both the preference write and notification delivery on the main thread.
    if (!NSThread.isMainThread) {
        dispatch_sync(dispatch_get_main_queue(), ^{
            ks999_setShareSaveEnabled(enabled);
        });
        return;
    }
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:KS999ShareSaveEnabledKey];
    [NSNotificationCenter.defaultCenter postNotificationName:KS999ShareSaveDidChangeNotification object:nil];
}

NSString *const KS999AutoScrollNextEnabledKey = @"com.ygxmm.ks999.auto_scroll_next";
static dispatch_once_t ks999_autoScrollNextPreferenceOnce;
static atomic_bool ks999_autoScrollNextPreferenceCache;

static void ks999_loadAutoScrollNextPreference(void) {
    dispatch_once(&ks999_autoScrollNextPreferenceOnce, ^{
        // Missing preference is off. Reading the setting never writes a default.
        BOOL enabled = [NSUserDefaults.standardUserDefaults boolForKey:KS999AutoScrollNextEnabledKey];
        atomic_store(&ks999_autoScrollNextPreferenceCache, enabled);
    });
}

BOOL ks999_isAutoScrollNextEnabled(void) {
    ks999_loadAutoScrollNextPreference();
    return atomic_load(&ks999_autoScrollNextPreferenceCache);
}

void ks999_setAutoScrollNextEnabled(BOOL enabled) {
    ks999_loadAutoScrollNextPreference();
    // Persist first; publish the matching snapshot only after the write.
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:KS999AutoScrollNextEnabledKey];
    atomic_store(&ks999_autoScrollNextPreferenceCache, enabled);
}

NSString *const KS999StartupMuteEnabledKey = @"com.ygxmm.ks999.startup_mute";
static dispatch_once_t ks999_startupMutePreferenceOnce;
static atomic_bool ks999_startupMutePreferenceCache;

static void ks999_loadStartupMutePreference(void) {
    dispatch_once(&ks999_startupMutePreferenceOnce, ^{
        // Missing preference is off. Reading the setting never writes a default.
        BOOL enabled = [NSUserDefaults.standardUserDefaults boolForKey:KS999StartupMuteEnabledKey];
        atomic_store(&ks999_startupMutePreferenceCache, enabled);
    });
}

BOOL ks999_isStartupMuteEnabled(void) {
    ks999_loadStartupMutePreference();
    return atomic_load(&ks999_startupMutePreferenceCache);
}

void ks999_setStartupMuteEnabled(BOOL enabled) {
    ks999_loadStartupMutePreference();
    // Publish the immutable snapshot only after the persisted value is committed.
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:KS999StartupMuteEnabledKey];
    atomic_store(&ks999_startupMutePreferenceCache, enabled);
}

NSString *const KS999CaptionCleanupKey = @"com.ygxmm.ks999.caption_cleanup";
static dispatch_once_t ks999_captionCleanupPreferenceOnce;
static atomic_bool ks999_captionCleanupPreferenceCache;

static void ks999_loadCaptionCleanupPreference(void) {
    dispatch_once(&ks999_captionCleanupPreferenceOnce, ^{
        BOOL enabled = [NSUserDefaults.standardUserDefaults boolForKey:KS999CaptionCleanupKey];
        atomic_store(&ks999_captionCleanupPreferenceCache, enabled);
    });
}

BOOL ks999_isCaptionCleanupEnabled(void) {
    ks999_loadCaptionCleanupPreference();
    return atomic_load(&ks999_captionCleanupPreferenceCache);
}

void ks999_setCaptionCleanupEnabled(BOOL enabled) {
    ks999_loadCaptionCleanupPreference();
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:KS999CaptionCleanupKey];
    atomic_store(&ks999_captionCleanupPreferenceCache, enabled);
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
