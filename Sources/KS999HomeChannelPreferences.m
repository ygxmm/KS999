#import "KS999HomeChannelPreferences.h"
#import "KS999HomeChannelDirectory.h"
#include <errno.h>
#include <stdlib.h>
#include <string.h>

NSString *const KS999HiddenHomeChannelIDsKey = @"com.ygxmm.ks999.hidden_home_channel_ids";
NSString *const KS999HomeChannelSortHiddenKey = @"com.ygxmm.ks999.hide_home_channel_sort";
NSNotificationName const KS999HomeChannelPreferencesDidChangeNotification = @"com.ygxmm.ks999.home_channel_preferences_changed";

// Missing values are read-only defaults; writes notify only after leaving HCLock.

static NSObject *HCLock(void) {
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    return lock;
}

// Canonical signed q16 cubePageId, not a guessed channel/page-name mapping.
static NSString *HCIdentifier(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *text = [[NSString alloc] initWithString:value];
    if (!text.length || text.length > 20) return nil;
    const char *bytes = text.UTF8String;
    if (!bytes || strlen(bytes) != text.length) return nil;
    NSUInteger start = bytes[0] == '-' ? 1 : 0;
    if (start == text.length) return nil;
    for (NSUInteger i = start; i < text.length; i++)
        if (bytes[i] < '0' || bytes[i] > '9') return nil;
    errno = 0;
    char *end = NULL;
    long long page = strtoll(bytes, &end, 10);
    if (errno == ERANGE || !end || *end) return nil;
    return [text isEqualToString:[NSString stringWithFormat:@"%lld", page]] ? text : nil;
}

// Caller holds HCLock. Validate the WHOLE persisted array; never repair it on read.
// A malformed value reads empty, but cannot be overwritten by a hide transaction.
static NSSet<NSString *> *HCReadHiddenLocked(BOOL *valid) {
    id raw = [NSUserDefaults.standardUserDefaults objectForKey:KS999HiddenHomeChannelIDsKey];
    *valid = raw == nil || [raw isKindOfClass:NSArray.class];
    if (!*valid || !raw) return [NSSet set];
    NSMutableSet *ids = [NSMutableSet set];
    for (id value in raw) {
        NSString *identifier = HCIdentifier(value);
        if (!identifier) { *valid = NO; return [NSSet set]; }
        [ids addObject:identifier]; // Unknown but valid stored IDs must survive.
    }
    return [ids copy];
}

static BOOL HCReadSortLocked(void) {
    id raw = [NSUserDefaults.standardUserDefaults objectForKey:KS999HomeChannelSortHiddenKey];
    return [raw isKindOfClass:NSNumber.class] ? [raw boolValue] : NO;
}

static void HCNotify(void) {
    // No snapshot payload: rapid writes notify readers of the latest state.
    // Always called after leaving HCLock; observers may synchronously reenter.
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:KS999HomeChannelPreferencesDidChangeNotification object:nil];
    });
}

NSSet<NSString *> *ks999_hiddenHomeChannelIDs(void) {
    @synchronized (HCLock()) {
        BOOL valid = NO;
        return HCReadHiddenLocked(&valid);
    }
}

BOOL ks999_isHomeChannelHidden(NSString *identifier) {
    NSString *key = HCIdentifier(identifier);
    return key && [ks999_hiddenHomeChannelIDs() containsObject:key];
}

BOOL ks999_setHomeChannelHidden(NSString *identifier, BOOL hidden) {
    if (!NSThread.isMainThread || !ks999_homeChannelCatalogIsConfirmed()) return NO;
    NSString *key = HCIdentifier(identifier);
    if (!key) return NO;
    NSArray<NSDictionary<NSString *, id> *> *catalog = ks999_homeChannelCatalog();
    if (!catalog.count) return NO;
    NSMutableSet<NSString *> *known = [NSMutableSet set];
    for (NSDictionary *entry in catalog) [known addObject:entry[@"id"]];
    if (![known containsObject:key]) return NO; // Even unknown unhide cannot write.
    BOOL changed = NO;
    @synchronized (HCLock()) {
        BOOL valid = NO;
        NSSet<NSString *> *before = HCReadHiddenLocked(&valid); // Fresh, never cached.
        if (!valid) return NO;
        NSMutableSet<NSString *> *after = [before mutableCopy];
        if (hidden) [after addObject:key]; else [after removeObject:key];
        NSMutableSet<NSString *> *visible = [known mutableCopy];
        [visible minusSet:after];
        if (!visible.count) return NO; // Also guards a catalog shrink.
        changed = ![after isEqualToSet:before];
        if (changed) {
            NSArray *stored = [[after allObjects] sortedArrayUsingSelector:@selector(compare:)];
            [NSUserDefaults.standardUserDefaults setObject:stored forKey:KS999HiddenHomeChannelIDsKey];
        }
    }
    if (changed) HCNotify();
    return YES;
}

BOOL ks999_isHomeChannelSortHidden(void) {
    @synchronized (HCLock()) { return HCReadSortLocked(); }
}

void ks999_setHomeChannelSortHidden(BOOL hidden) {
    if (!NSThread.isMainThread) return;
    BOOL changed = NO;
    @synchronized (HCLock()) {
        changed = HCReadSortLocked() != !!hidden;
        if (changed) [NSUserDefaults.standardUserDefaults setBool:!!hidden forKey:KS999HomeChannelSortHiddenKey];
    }
    if (changed) HCNotify();
}
