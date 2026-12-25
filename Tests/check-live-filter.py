"""KS999 live scope, controller binding and native admission contracts."""
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HOOK = (ROOT / 'Hooks/KS999FeaturedAdHooks.xm').read_text()
CONFIG = (ROOT / 'Sources/KS999Config.m').read_text()
UI = (ROOT / 'Sources/KS999SettingsController.m').read_text()


def block(text, start):
    return text.split(start, 1)[1].split('\n}', 1)[0]


class LiveFilter(unittest.TestCase):
    def test_independent_scope_storage_and_default_off(self):
        load = block(CONFIG, 'static KS999FilterScope ks999_readScope(')
        for check in ('NSNumber.class', 'CFBooleanGetTypeID()', 'return KS999FilterOff;',
                      'number == KS999FilterFeatured', 'number == KS999FilterAll'):
            self.assertIn(check, load)
        save = block(CONFIG, 'static BOOL ks999_saveScope(')
        self.assertLess(save.index('setInteger:'), save.index('ks999_readScope(defaults, key)'))
        self.assertIn('atomic_store(cache, saved)', save)
        self.assertIn('return saved == mode;', save)
        for name, title in [('live', 'Live'), ('ai', 'AI')]:
            key = 'KS999' + title + 'FilterModeKey'
            cache = 'ks999_' + name + 'ModeCache'
            self.assertIn(key + ' = @"com.ygxmm.ks999.' + name + '_filter_mode"', CONFIG)
            getter = 'ks999_' + name + 'FilterMode()'
            read = block(CONFIG, 'KS999FilterScope ' + getter[:-1])
            self.assertIn('dispatch_once(&once', read)
            self.assertIn('atomic_load(&' + cache + ')', read)
            self.assertIn('ks999_readScope(NSUserDefaults.standardUserDefaults, ' + key + ')', read)
            write = block(CONFIG, 'BOOL ks999_set' + title + 'FilterMode(')
            self.assertIn('!NSThread.isMainThread', write)
            self.assertLess(write.index(getter), write.index('ks999_saveScope('))
            self.assertIn(key + ', &' + cache + ', mode)', write)
            self.assertNotIn('setInteger:', read + load)

    def test_paired_optional_native_rows(self):
        for title in ('过滤全部直播', '只过滤精选直播', '过滤全部 AI 视频', '只过滤精选 AI 视频'):
            self.assertEqual(UI.count('@"' + title + '"'), 1)
        build = block(UI, 'static KS999ScopePair *ks999_makeScopePair(')
        self.assertEqual(build.count('ks999_makeScopeRow('), 2)
        self.assertLess(build.index('!all || !featured'), build.index('pair.allCell = all;'))
        self.assertIn('all.rightSwitch == featured.rightSwitch', build)
        for feature, arg in [('live', 'NO'), ('ai', 'YES')]:
            self.assertIn('if (self.' + feature + 'Pair)', UI)
            self.assertEqual(UI.count('page.' + feature + 'Pair = ks999_makeScopePair(page, ' + arg + ');'), 1)
            for option in ('all', 'featured'):
                self.assertIn('insertObject:self.' + feature + 'Pair.' + option + 'Cell', UI)
        self.assertNotIn('ks999_set', build)

    def test_owner_and_mutual_exclusion(self):
        delegate = block(UI, '- (void)settingItemCell:')
        toggle = block(UI, '- (void)ks999_toggleScope:')
        for feature in ('ai', 'live'):
            self.assertLess(delegate.index('sender != cell.rightSwitch'),
                            delegate.index('ks999_toggleScope:self.' + feature + 'Pair cell:cell'))
        for name in ('all', 'featured'):
            self.assertIn('ks999_validNativeSwitchCell(pair.' + name + 'Cell, pair.' + name + 'Item)', toggle)
            self.assertIn(name + 'Item.settingKey isEqualToString:', toggle)
            self.assertIn(name + 'Cell.delegate != self', toggle)
            self.assertIn(name + 'Cell.rightSwitch setOn:', toggle)
            self.assertIn(name + 'Item.currentValue =', toggle)
        self.assertIn('ks999_filterAfterToggle(current, option, enabled)', toggle)
        self.assertIn('ai ? ks999_setAIFilterMode(next) : ks999_setLiveFilterMode(next)', toggle)
        self.assertIn('if (!saved) next = ai ? ks999_aiFilterMode() : ks999_liveFilterMode();', toggle)
        self.assertNotIn('AutoScrollNext', toggle)

    def test_only_marked_videos_in_requested_scope(self):
        rules = block(HOOK, 'static KS999FeedRules ks999_feedRules(')
        self.assertIn('ks999_filterApplies(ks999_aiFilterMode(), featured)', rules)
        self.assertIn('objc_lookUpClass("KSDisclaimergeMessage")', rules)
        check = block(HOOK, 'static BOOL ks999_markedAIVideo(')
        self.assertIn('ks999_feedObject(feed, NSSelectorFromString(@"disclaimerMsgV2"))', check)
        self.assertIn('[message isKindOfClass:messageClass]', check)
        self.assertIn('NSSelectorFromString(@"addAiMark"), YES) && ks999_plainVideo(feed)', check)
        video = block(HOOK, 'static BOOL ks999_plainVideo(')
        for field in ('isVideo', 'isImage', 'isImageCollection', 'isKAtlasPhotos', 'isLivePhoto'):
            want = 'YES' if field == 'isVideo' else 'NO'
            self.assertIn('NSSelectorFromString(@"' + field + '"), ' + want, video)
        for name in ('caption', 'aigcLabel', 'aiSubtitleInfo', 'photoAiAnalyze', 'useAIGC', 'conversationalai'):
            self.assertNotIn(name, check + video)
        accept = block(HOOK, 'static BOOL ks999_feedAllowedAfterNative(')
        self.assertIn('knownFeed && rules.aiMessage && ks999_markedAIVideo(feed, rules.aiMessage)', accept)
        self.assertLess(accept.index('!nativeAllowed'), accept.index('ks999_markedAIVideo'))
        self.assertIn('!encoding', block(HOOK, 'static BOOL ks999_feedFlagMatches('))

    def test_native_first_and_no_scope_leak(self):
        for gate in ('featuredFilter', 'followSlideFilter', 'thanosFilter'):
            method = block(HOOK, '+ (BOOL)' + gate + ':(id)feed')
            flag = 'YES' if gate == 'featuredFilter' else 'NO'
            self.assertLess(method.index('%orig(feed)'), method.index('ks999_feedRules(' + flag + ')'))
        batch = block(HOOK, 'static id ks999_filterFeedList(')
        self.assertEqual(batch.count('ks999_feedRules(NO)'), 1)
        self.assertLess(batch.index('ks999_feedRules(NO)'), batch.index('for (id feed in feeds)'))
        self.assertEqual(HOOK.count('ks999_feedRules(YES)'), 1)
        self.assertIn('ks999_filterApplies(ks999_liveFilterMode(), featured)', HOOK)

    def test_model_not_author_or_stream_id(self):
        rule = block(HOOK, 'static BOOL ks999_feedAllowedAfterNative(')
        self.assertIn('if (!nativeAllowed || !feed) return nativeAllowed;', rule)
        self.assertIn('[feed isKindOfClass:rules.live]) return !rules.filterLive;', rule)
        self.assertIn('rules.filterLive && rules.live ? objc_lookUpClass("KSHomeLiveCardFeed")', HOOK)
        self.assertLess(rule.index('[feed isKindOfClass:rules.liveCard]'), rule.index('homeCardLiveFeed'))
        self.assertIn('return ![bound isKindOfClass:rules.live];', rule)
        self.assertNotIn('isLivePhoto', rule)
        for forbidden in ('liveStreamId', 'authorLiveStream', 'filterPrivateLive:',
                          'setHidden:', 'scrollToIndex', 'ks999_isAutoScrollNextEnabled'):
            self.assertNotIn(forbidden, HOOK)


if __name__ == '__main__':
    unittest.main()
