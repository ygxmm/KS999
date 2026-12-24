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
    def test_single_scope_and_no_settings_open_write(self):
        self.assertEqual(CONFIG.count('forKey:KS999LiveFilterModeKey'), 1)
        load = block(CONFIG, 'static KS999LiveFilterMode ks999_readLiveFilterMode(')
        for check in ('NSNumber.class', 'CFBooleanGetTypeID()', 'return KS999LiveFilterOff;'):
            self.assertIn(check, load)
        read = block(CONFIG, 'KS999LiveFilterMode ks999_liveFilterMode(')
        self.assertIn('dispatch_once(&once', read)
        self.assertIn('atomic_load(&ks999_liveModeCache)', read)
        write = block(CONFIG, 'BOOL ks999_setLiveFilterMode(')
        self.assertIn('!NSThread.isMainThread', write)
        self.assertLess(write.index('ks999_liveFilterMode()'), write.index('setInteger:'))
        self.assertLess(write.index('setInteger:'), write.index('ks999_readLiveFilterMode(defaults)'))
        self.assertIn('atomic_store(&ks999_liveModeCache, saved)', write)
        self.assertNotIn('setInteger:', read + load)

    def test_paired_optional_native_rows(self):
        for title in ('过滤全部直播', '只过滤精选直播'):
            self.assertEqual(UI.count('@"' + title + '"'), 1)
        build = block(UI, 'static void ks999_addOptionalLiveFilterSettings(')
        self.assertEqual(build.count('ks999_makeLiveRow('), 2)
        self.assertLess(build.index('!all || !featured'), build.index('page.liveAllCell = all;'))
        self.assertIn('all.rightSwitch == featured.rightSwitch', build)
        self.assertIn('if (self.liveAllCell && self.liveFeaturedCell)', UI)
        self.assertEqual(UI.count('ks999_addOptionalLiveFilterSettings(page);'), 1)
        self.assertNotIn('ks999_setLiveFilterMode', build)

    def test_owner_and_mutual_exclusion(self):
        self.assertEqual(UI.count('ks999_setLiveFilterMode('), 1)
        delegate = block(UI, '- (void)settingItemCell:')
        self.assertLess(delegate.index('sender != cell.rightSwitch'), delegate.index('ks999_toggleLiveFilter:'))
        toggle = block(UI, '- (void)ks999_toggleLiveFilter:')
        for name in ('liveAll', 'liveFeatured'):
            self.assertIn('ks999_validNativeSwitchCell(self.' + name + 'Cell, self.' + name + 'Item)', toggle)
            self.assertIn(name + 'Item.settingKey isEqualToString:', toggle)
            self.assertIn(name + 'Cell.delegate != self', toggle)
            self.assertIn(name + 'Cell.rightSwitch setOn:', toggle)
            self.assertIn(name + 'Item.currentValue =', toggle)
        self.assertIn('ks999_liveFilterAfterToggle(ks999_liveFilterMode(), option, enabled)', toggle)
        self.assertIn('if (!ks999_setLiveFilterMode(next)) next = ks999_liveFilterMode();', toggle)
        self.assertNotIn('AutoScrollNext', toggle)

    def test_native_first_and_no_scope_leak(self):
        for gate in ('featuredFilter', 'followSlideFilter', 'thanosFilter'):
            method = block(HOOK, '+ (BOOL)' + gate + ':(id)feed')
            flag = 'YES' if gate == 'featuredFilter' else 'NO'
            self.assertLess(method.index('%orig(feed)'), method.index('ks999_feedRules(' + flag + ')'))
        batch = block(HOOK, 'static id ks999_filterFeedList(')
        self.assertEqual(batch.count('ks999_feedRules(NO)'), 1)
        self.assertLess(batch.index('ks999_feedRules(NO)'), batch.index('for (id feed in feeds)'))
        self.assertEqual(HOOK.count('ks999_feedRules(YES)'), 1)
        self.assertIn('ks999_liveFilterApplies(ks999_liveFilterMode(), featured)', HOOK)

    def test_model_not_author_or_stream_id(self):
        rule = block(HOOK, 'static BOOL ks999_feedAllowedAfterNative(')
        self.assertIn('if (!nativeAllowed || !feed) return nativeAllowed;', rule)
        self.assertIn('[feed isKindOfClass:rules.live]) return !rules.filterLive;', rule)
        self.assertIn('rules.filterLive && rules.live ? objc_lookUpClass("KSHomeLiveCardFeed")', HOOK)
        self.assertLess(rule.index('[feed isKindOfClass:rules.liveCard]'), rule.index('homeCardLiveFeed'))
        self.assertIn('return ![bound isKindOfClass:rules.live];', rule)
        for forbidden in ('liveStreamId', 'isLivePhoto', 'authorLiveStream', 'filterPrivateLive:',
                          'setHidden:', 'scrollToIndex', 'ks999_isAutoScrollNextEnabled'):
            self.assertNotIn(forbidden, HOOK)


if __name__ == '__main__':
    unittest.main()
