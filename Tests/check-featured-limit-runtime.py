#!/usr/bin/env python3
"""Contracts for attaching the day limit only to the verified Featured gate."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
HOOK = (ROOT / 'Hooks/KS999FeaturedAdHooks.xm').read_text()
CONFIG_H = (ROOT / 'Sources/KS999Config.h').read_text()
CONFIG = (ROOT / 'Sources/KS999Config.m').read_text()
POLICY = (ROOT / 'Headers/KS999FeaturedVideoPolicy.h').read_text()


def body(source, signature):
    occurrence = source.index(signature)
    signature_brace = signature.rfind('{')
    if signature_brace >= 0:
        start = occurrence + signature_brace
    else:
        while True:
            start = source.find('{', occurrence + len(signature))
            semicolon = source.find(';', occurrence + len(signature))
            if start < 0:
                raise AssertionError('missing implementation: ' + signature)
            if semicolon < 0 or start < semicolon:
                break
            occurrence = source.find(signature, occurrence + len(signature))
            if occurrence < 0:
                raise AssertionError('missing implementation: ' + signature)
    depth = 0
    for token in re.finditer(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/|[{}]', source[start:]):
        if token.group() == '{':
            depth += 1
        elif token.group() == '}':
            depth -= 1
            if depth == 0:
                return source[start + 1:start + token.start()]
    raise AssertionError('unclosed implementation: ' + signature)


class FeaturedLimitRuntimeContracts(unittest.TestCase):
    def test_exact_gate_and_original_native_decision_is_first(self):
        featured = body(HOOK, '+ (BOOL)featuredFilter:(id)feed {')
        thanos = body(HOOK, '+ (BOOL)thanosFilter:(id)feed {')
        follow = body(HOOK, '+ (BOOL)followSlideFilter:(id)feed {')
        self.assertEqual(featured.count('%orig(feed)'), 1)
        self.assertIn('const BOOL nativeAllowed = %orig(feed);', featured)
        self.assertIn('ks999_feedAllowedAfterNative(feed, nativeAllowed, ks999_feedRules(YES))', featured)
        self.assertEqual(HOOK.count('ks999_feedRules(YES)'), 1)
        for other in (thanos, follow, body(HOOK, 'static id ks999_filterFeedList(')):
            self.assertIn('ks999_feedRules(NO)', other)
            self.assertNotIn('ks999_featuredWorkExpired', other)
        self.assertIn('return nativeAllowed;', body(HOOK, 'static BOOL ks999_feedAllowedAfterNative('))
        for alias in ('KS999KwaiBrowseAdListFilter', 'KS999KwaiProfileAdModel',
                      'KS999KwaiFollowAdModel', 'KS999KwaiLocalAdModel', 'KS999KwaiBasePageModel'):
            section = HOOK.split('%hook ' + alias, 1)[1].split('%end', 1)[0]
            self.assertNotIn('ks999_featuredWorkExpired', section)

    def test_work_identity_live_bypass_and_timestamp_abi(self):
        expiry = body(HOOK, 'static BOOL ks999_featuredWorkExpired(')
        rules = body(HOOK, 'static KS999FeedRules ks999_feedRules(')
        accept = body(HOOK, 'static BOOL ks999_feedAllowedAfterNative(')
        getter = body(HOOK, 'static id ks999_feedObject(')
        self.assertIn('rules.days = featured ? ks999_featuredVideoDays() : 0;', rules)
        self.assertIn('(rules.filterAds || rules.days || rules.aiMessage) ? objc_lookUpClass("KSFeed")', rules)
        self.assertIn('(rules.filterLive || rules.days) ? objc_lookUpClass("KSLiveFeed")', rules)
        self.assertIn('rules.work && [feed isKindOfClass:rules.work]', accept)
        self.assertIn('!knownFeed || !rules.days || !ks999_featuredWorkExpired(feed, rules.days)', accept)
        self.assertLess(accept.index('[feed isKindOfClass:rules.live]'), accept.index('ks999_featuredWorkExpired'))
        for token in ('ks999_feedObject(feed, NSSelectorFromString(@"timestamp"))',
                      'CFBooleanGetTypeID()', 'ks999_featuredVideoExpired'):
            self.assertIn(token, expiry)
        self.assertIn('class_getInstanceMethod(object_getClass(feed), selector)', getter)
        self.assertIn('strcmp(encoding, "@16@0:8") != 0', getter)
        self.assertLess(getter.index('strcmp(encoding'), getter.index('objc_msgSend'))
        self.assertIn('@catch (__unused NSException *exception)', expiry)
        for forbidden in ('setHidden:', 'setContentOffset:', 'setFrame:', 'dispatch_after',
                          'filterOutput:', 'validFeedsWithObjects:', 'setFeeds:'):
            self.assertNotIn(forbidden, expiry + rules + getter + accept)

    def test_private_preference_is_default_zero_and_read_from_atomic_snapshot(self):
        self.assertIn('KS999FeaturedVideoDaysKey', CONFIG_H)
        self.assertIn('NSUInteger ks999_featuredVideoDays(void)', CONFIG_H)
        self.assertEqual(CONFIG.count('setInteger:(NSInteger)days forKey:KS999FeaturedVideoDaysKey'), 1)
        self.assertIn('static atomic_uint ks999_featuredDaysCache;', CONFIG)
        self.assertIn('atomic_store(&ks999_featuredDaysCache, saved);', CONFIG)
        getter = body(CONFIG, 'NSUInteger ks999_featuredVideoDays(')
        self.assertIn('dispatch_once(&once', getter)
        self.assertIn('uint32_t saved = 0;', getter)
        self.assertIn('ks999_readFeaturedDays(NSUserDefaults.standardUserDefaults, &saved);', getter)
        self.assertIn('return atomic_load(&ks999_featuredDaysCache);', getter)
        setter = body(CONFIG, 'BOOL ks999_setFeaturedVideoDays(')
        self.assertIn('if (!NSThread.isMainThread || days > INT32_MAX) return NO;', setter)
        self.assertIn('ks999_featuredVideoDays();', setter)
        self.assertIn('if (!ks999_readFeaturedDays(defaults, &saved) || saved != days) return NO;', setter)
        self.assertNotIn('registerDefaults', CONFIG)
        self.assertIn('nowSeconds > timestamp + (double)days * 86400.0', POLICY)
        self.assertIn('timestamp > 1.0e12', POLICY)
        self.assertIn('if (days == 0', POLICY)


if __name__ == '__main__':
    unittest.main()