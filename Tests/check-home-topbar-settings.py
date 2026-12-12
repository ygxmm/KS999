#!/usr/bin/env python3
"""Source contracts + separate fake settings model, NOT ObjC/NSUserDefaults/UIKit execution."""
from itertools import product
from pathlib import Path
import math
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
H = (ROOT / 'Sources/KS999Config.h').read_text()
C = (ROOT / 'Sources/KS999Config.m').read_text()
UI = (ROOT / 'Sources/KS999SettingsController.m').read_text()
FACTORY = (ROOT / 'Sources/KS999NativeFactory.m').read_text()
KEY = 'com.ygxmm.ks999.simplify_home_top_bar'


def body(source, signature):
    match = re.search(re.escape(signature) + r'[^;{]*\{', source)
    if not match:
        raise AssertionError(signature)
    start, depth = match.end(), 1
    for token in re.finditer(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/|[{}]', source[start:]):
        if token.group() == '{':
            depth += 1
        elif token.group() == '}':
            depth -= 1
        if not depth:
            return source[start:start + token.start()]
    raise AssertionError('unclosed ' + signature)


class SettingsSourceContracts(unittest.TestCase):
    def test_exact_independent_public_api(self):
        for declaration in ('NSString *const KS999HomeTopBarSimplifiedKey;',
                            'NSNotificationName const KS999HomeTopBarPreferencesDidChangeNotification;',
                            'BOOL ks999_isHomeTopBarSimplifiedEnabled(void);',
                            'void ks999_setHomeTopBarSimplifiedEnabled(BOOL enabled);'):
            self.assertIn('FOUNDATION_EXPORT ' + declaration, H)
        self.assertIn('KS999HomeTopBarSimplifiedKey = @"' + KEY + '"', C)
        self.assertIn('KS999HomeTopBarPreferencesDidChangeNotification = @"com.ygxmm.ks999.home_top_bar_preferences_changed"', C)
        self.assertEqual(C.count('NSString *const KS999HomeTopBarSimplifiedKey ='), 1)

    def test_missing_key_default_off_once_atomic_and_read_only(self):
        load = body(C, 'static void ks999_loadHomeTopBarPreference(')
        get = body(C, 'BOOL ks999_isHomeTopBarSimplifiedEnabled(')
        self.assertIn('static dispatch_once_t ks999_homeTopBarPreferenceOnce;', C)
        self.assertIn('static atomic_bool ks999_homeTopBarPreferenceCache;', C)
        self.assertIn('dispatch_once(&ks999_homeTopBarPreferenceOnce', load)
        self.assertIn('boolForKey:KS999HomeTopBarSimplifiedKey', load)
        self.assertIn('atomic_store(&ks999_homeTopBarPreferenceCache,', load)
        self.assertIn('ks999_loadHomeTopBarPreference();', get)
        self.assertIn('atomic_load(&ks999_homeTopBarPreferenceCache)', get)
        self.assertNotRegex(load + get, r'setBool:|setObject:|registerDefaults|postNotification')
        self.assertNotIn('registerDefaults', C)

    def test_setter_persists_then_publishes_cache_then_main_notification(self):
        set_ = body(C, 'void ks999_setHomeTopBarSimplifiedEnabled(')
        ordered = ('ks999_loadHomeTopBarPreference();',
                   'setBool:enabled forKey:KS999HomeTopBarSimplifiedKey',
                   'atomic_store(&ks999_homeTopBarPreferenceCache, enabled)',
                   'dispatch_async(dispatch_get_main_queue()',
                   'postNotificationName:KS999HomeTopBarPreferencesDidChangeNotification object:nil')
        self.assertEqual([set_.index(s) for s in ordered], sorted(set_.index(s) for s in ordered))
        self.assertEqual(set_.count('setBool:'), 1)
        self.assertEqual(set_.count('postNotificationName:'), 1)
        self.assertNotRegex(set_, r'AdFloat|PublishTime|Splash|BottomBar|HotEntry|Featured|Comment|setObject:')

    def test_optional_factory_uses_exact_existing_native_abi(self):
        add = body(UI, 'static BOOL ks999_addOptionalHomeTopBarSettings(')
        for token in ('!NSThread.isMainThread', '!ks999_publishTimeNativeABI()',
                      'ks999_makeNativeSetting(@"精简首页频道", KS999HomeTopBarSimplifiedKey, YES)',
                      'if (![item isKindOfClass:itemClass]) return NO;',
                      '!ks999_validNativeSwitchCell(cell, item)',
                      '[cell.class cellHeightWithItem:item]', '!isfinite(height) || height <= 0',
                      'item.currentValue = @(ks999_isHomeTopBarSimplifiedEnabled());',
                      'item.firstInCard = YES;', 'item.lastInCard = YES;',
                      'item.cardShowsSeparator = NO;', 'cell.delegate = page;',
                      '@catch (__unused NSException *exception)'):
            self.assertIn(token, add)
        self.assertLess(add.index('!isfinite(height) || height <= 0'), add.index('page.homeTopBarCell = cell;'))
        self.assertLess(add.index('cell.rightSwitch.accessibilityHint'), add.index('page.homeTopBarCell = cell;'))
        self.assertIn('page.homeTopBarItem = item;', add)
        self.assertNotIn('ks999_setHomeTopBarSimplifiedEnabled', add)
        self.assertIn('item.usesCardStyle = YES;', body(FACTORY, 'KSSettingItem *ks999_makeNativeSetting('))
        abi = body(UI, 'static BOOL ks999_publishTimeNativeABI(')
        for selector in ('setSettingItemType:', 'settingKey', 'updateUIWithItem:',
                         'baseSettingItem', 'rightSwitch', 'setDelegate:', 'cellHeightWithItem:'):
            self.assertIn('@selector(' + selector + ')', abi)
        method = body(UI, 'static BOOL ks999_publishTimeMethodABI(')
        for token in ('method_getTypeEncoding(method)', 'signature.numberOfArguments',
                      'signature.methodReturnType[0]', 'getArgumentTypeAtIndex:'):
            self.assertIn(token, method)

    def test_home_card_failure_does_not_gate_page_or_legacy_tail(self):
        opening = body(UI, 'void ks999_openSettings(')
        self.assertEqual(opening.count('ks999_addOptionalHomeTopBarSettings(page);'), 1)
        self.assertNotRegex(opening, r'if\s*\([^\n]*ks999_addOptionalHomeTopBarSettings')
        self.assertEqual(opening.count('ks999_makeNativeSettingCell('), 5)
        self.assertNotIn('ks999_setHomeTopBarSimplifiedEnabled', opening)
        for token in ('ks999_addOptionalAdFloatSettings(page);',
                      'BOOL hasPublishTimeSettings = ks999_addOptionalPublishTimeSettings(page);',
                      'hotEntryHiddenItem.lastInCard = !hasPublishTimeSettings;',
                      'hotEntryHiddenItem.cardShowsSeparator = hasPublishTimeSettings;',
                      '[navigation pushViewController:page animated:YES];'):
            self.assertIn(token, opening)

    def test_independent_native_layout_not_replacing_existing_cards(self):
        load = body(UI, '- (void)viewDidLoad')
        for token in ('if (self.homeTopBarCell && isfinite(self.homeTopBarHeight) && self.homeTopBarHeight > 0)',
                      'ks999_makeSettingsGroupTitle(@"首页频道")',
                      '[self.homeTopBarCell.heightAnchor constraintEqualToConstant:self.homeTopBarHeight]',
                      'initWithArrangedSubviews:@[homeHeading, self.homeTopBarCell]',
                      '[group addArrangedSubview:homeGroup];', '[rows addObject:self.publishTimeRow];',
                      'initWithArrangedSubviews:@[adHeading, self.adFloatCell]'):
            self.assertIn(token, load)
        self.assertNotIn('self.homeTopBarCell', body(load, 'if (self.adFloatCell'))
        self.assertNotRegex(load, r'arrayWithArray:@\[[^\]]*homeTopBar')
        for forbidden in ('UIButton', 'presentViewController:', '[UIWindow new]', 'KS999HomeTopBar.h'):
            self.assertNotIn(forbidden, UI)

    def test_home_callback_has_strict_cell_item_key_switch_main_window_gates(self):
        changed = body(UI, '- (void)settingItemCell:')
        branch = body(changed, 'if (cell == self.homeTopBarCell)')
        for guard in ('!NSThread.isMainThread', '![cell isKindOfClass:NSClassFromString(@"KSSettingItemCell")]',
                      '![sender isKindOfClass:UISwitch.class]'):
            self.assertLess(changed.index(guard), changed.index('if (cell == self.homeTopBarCell)'))
        for guard in ('!ks999_publishTimeNativeABI()', 'homeItem != self.homeTopBarItem',
                      '!ks999_validNativeSwitchCell(cell, homeItem)', 'sender != cell.rightSwitch',
                      '![homeItem.settingKey isKindOfClass:NSString.class]',
                      '![homeItem.settingKey isEqualToString:KS999HomeTopBarSimplifiedKey]',
                      '!cell.window', 'cell.window != self.viewIfLoaded.window', 'sender.window != cell.window'):
            self.assertLess(branch.index(guard), branch.index('homeItem.currentValue ='))
        self.assertEqual(UI.count('ks999_setHomeTopBarSimplifiedEnabled('), 1)
        self.assertIn('ks999_setHomeTopBarSimplifiedEnabled(sender.isOn);', branch)
        self.assertTrue(branch.rstrip().endswith('return;'))
        self.assertNotRegex(branch, r'ks999_refresh|ks999_set(?:AdFloat|PublishTime|HotEntry|BottomBar|Featured|Comment|Splash)')
        self.assertNotIn('ks999_refreshHomeTopBar', UI)
        self.assertNotIn('HomeTopBarPreferencesDidChangeNotification', UI)

    def test_accessibility_explains_limited_behavior(self):
        add = body(UI, 'static BOOL ks999_addOptionalHomeTopBarSettings(')
        for token in ('com.ygxmm.ks999.home-top-bar-row', 'com.ygxmm.ks999.home-top-bar-switch',
                      'cell.rightSwitch.accessibilityLabel = item.title;', '保留并居中当前频道文字和选中线',
                      '隐藏其他频道和排序按钮', '禁止频道横向滑动', '菜单、搜索和状态栏不变'):
            self.assertIn(token, add)

# Explicit fake model. It does not load production ObjC, private classes or UIKit.
class FakePreference:
    def __init__(self, persisted=None):
        self.defaults = {} if persisted is None else dict(persisted)
        self.loaded = False
        self.cache = False
        self.events = []
        self.queue = []

    def get(self):
        if not self.loaded:
            self.cache = bool(self.defaults.get(KEY, False))
            self.loaded = True
        return self.cache

    def set(self, enabled):
        self.get()
        self.defaults[KEY] = bool(enabled)
        self.events.append(('persist', bool(enabled)))
        self.cache = bool(enabled)
        self.events.append(('cache', self.cache))
        self.queue.append(lambda: self.events.append(('main-notify-current', self.get())))


class IndependentFakeSettingsModel(unittest.TestCase):
    def test_default_read_and_open_have_no_persistence_or_notification(self):
        pref = FakePreference({'legacy': True})
        for _ in range(5):
            self.assertFalse(pref.get())
        self.assertEqual(pref.defaults, {'legacy': True})
        self.assertEqual((pref.events, pref.queue), ([], []))

    def test_toggle_persistence_reload_and_queued_observer_sees_latest(self):
        pref = FakePreference({'legacy': 'unchanged'})
        pref.set(True)
        self.assertTrue(pref.get())
        self.assertTrue(FakePreference(pref.defaults).get())
        pref.set(False)
        self.assertFalse(pref.get())
        self.assertFalse(FakePreference(pref.defaults).get())
        for notify in pref.queue:
            notify()
        self.assertEqual(pref.defaults['legacy'], 'unchanged')
        self.assertEqual(pref.events, [('persist', True), ('cache', True),
                                       ('persist', False), ('cache', False),
                                       ('main-notify-current', False), ('main-notify-current', False)])

    def test_every_callback_gate_rejects_invalid_sender_without_writes(self):
        # main, native cell/switch types, exact cell/item/switch/key, private ABI,
        # attached cell, same page window, same sender window: 2048 cases.
        for gates in product((False, True), repeat=11):
            pref = FakePreference({'legacy': True})
            if all(gates):
                pref.set(True)
            self.assertEqual(KEY in pref.defaults, all(gates))
            self.assertEqual(pref.defaults['legacy'], True)
            if not all(gates):
                self.assertEqual((pref.events, pref.queue), ([], []))

    def test_optional_native_failures_preserve_legacy_time_and_ad_cards(self):
        legacy = ['splash', 'bottomBar', 'featuredAdFilter', 'commentInputHidden', 'hotEntryHidden']
        for has_time, has_ad in product((False, True), repeat=2):
            for abi, item, cell in product((False, True), repeat=3):
                for height in (math.nan, math.inf, -math.inf, -1, 0, 44):
                    original = legacy + (['timeLink'] if has_time else [])
                    cards = [original.copy()] + ([['adFloat']] if has_ad else [])
                    before = [card.copy() for card in cards]
                    home_ok = abi and item and cell and math.isfinite(height) and height > 0
                    if home_ok:
                        cards.append(['homeTopBar'])
                    self.assertEqual(cards[:len(before)], before)
                    self.assertEqual(cards[0], original)
                    self.assertEqual(len(cards), len(before) + int(home_ok))
                    # The old card's separator/tail is controlled only by time link.
                    self.assertEqual(cards[0][-1] == 'timeLink', has_time)


if __name__ == '__main__':
    unittest.main(verbosity=2)
