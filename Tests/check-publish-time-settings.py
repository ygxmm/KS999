#!/usr/bin/env python3
"""Source contracts plus INDEPENDENT pure model; NOT compiled Objective-C/UIKit tests."""
from pathlib import Path
import math
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
H = (ROOT / 'Sources/KS999Config.h').read_text()
C = (ROOT / 'Sources/KS999Config.m').read_text()
S = (ROOT / 'Sources/KS999SettingsController.m').read_text()


def body(source, signature):
    start = source.index('{', source.index(signature))
    depth = 0
    for token in re.finditer(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/|[{}]', source[start:]):
        if token.group() == '{':
            depth += 1
        elif token.group() == '}':
            depth -= 1
            if not depth:
                return source[start + 1:start + token.start()]
    raise AssertionError('unterminated ' + signature)


class ProductionSourceContracts(unittest.TestCase):
    def test_fixed_api_and_legacy_keys(self):
        for declaration in ('NSString *const KS999PublishTimeEnabledKey;', 'NSString *const KS999PublishTimeColorKey;',
                            'NSNotificationName const KS999PublishTimePreferencesDidChangeNotification;',
                            'BOOL ks999_isPublishTimeEnabled(void);', 'void ks999_setPublishTimeEnabled(BOOL enabled);',
                            'UIColor *ks999_publishTimeColor(void);', 'void ks999_setPublishTimeColor(UIColor *color);'):
            self.assertIn('FOUNDATION_EXPORT ' + declaration, H)
        for key in ('show_publish_time', 'publish_time_color', 'remove_splash_ads', 'bottom_bar_transparent',
                    'filter_featured_ads', 'hide_comment_input_bar', 'hide_hot_entry'):
            self.assertIn('@"com.ygxmm.ks999.' + key + '"', C)
        self.assertNotRegex(H + C + S, r'(?i)publish(?:region|location)|属地|IP属地')

    def test_no_default_write_and_synchronized_reads(self):
        load = body(C, 'static void ks999_loadPublishTimePreferencesLocked(')
        self.assertIn('boolForKey:KS999PublishTimeEnabledKey', load)
        self.assertIn('[UIColor colorWithWhite:1 alpha:.85]', load)
        self.assertNotRegex(load, r'setBool:|setObject:|registerDefaults')
        for sig in ('BOOL ks999_isPublishTimeEnabled(', 'UIColor *ks999_publishTimeColor('):
            get = body(C, sig)
            self.assertIn('@synchronized (ks999_publishTimePreferenceLock())', get)
            self.assertIn('ks999_loadPublishTimePreferencesLocked();', get)
            self.assertNotRegex(get, r'setBool:|setObject:')

    def test_rejects_nonfinite_and_unsupported_components(self):
        rgba = body(C, 'static BOOL ks999_publishTimeFiniteRGBA(')
        for token in ('isKindOfClass:UIColor.class', 'getRed:&r green:&g blue:&b alpha:&a',
                      'if (![color getWhite:&white alpha:&a]) return NO;', 'r = g = b = white;'):
            self.assertIn(token, rgba)
        for x in 'rgba':
            self.assertIn('!isfinite(' + x + ')', rgba)
            self.assertIn(x + ' < 0 || ' + x + ' > 1', rgba)
        encode = body(C, 'static NSString *ks999_publishTimeHex(')
        self.assertIn('if (!ks999_publishTimeFiniteRGBA(color, rgba)) return nil;', encode)
        self.assertIn('@"#%02X%02X%02X%02X"', encode)
        self.assertEqual(encode.count('lround('), 4)

    def test_strict_hex_decoder_cannot_partial_parse(self):
        decode = body(C, 'static UIColor *ks999_publishTimeColorFromHex(')
        for token in ('isKindOfClass:NSString.class', '[value length] != 9', "[value characterAtIndex:0] != '#'",
                      'index < 9', "c >= '0' && c <= '9'", "c >= 'A' && c <= 'F'",
                      "c >= 'a' && c <= 'f'", 'else return nil;', 'packed = (packed << 4) | digit;'):
            self.assertIn(token, decode)
        self.assertNotIn('NSScanner', decode)

    def test_setters_persist_before_cache_and_main_notification(self):
        for sig, write, cache in (
            ('void ks999_setPublishTimeEnabled(', 'setBool:enabled forKey:KS999PublishTimeEnabledKey', 'ks999_publishTimeEnabledCache = enabled;'),
            ('void ks999_setPublishTimeColor(', 'setObject:hex forKey:KS999PublishTimeColorKey', 'ks999_publishTimeColorCache = canonicalColor;')):
            setter = body(C, sig)
            self.assertIn('@synchronized (ks999_publishTimePreferenceLock())', setter)
            self.assertLess(setter.index(write), setter.index(cache))
            self.assertLess(setter.index(cache), setter.index('ks999_notifyPublishTimePreferencesChanged();'))
        setter = body(C, 'void ks999_setPublishTimeColor(')
        self.assertLess(setter.index('if (!hex) return;'), setter.index('setObject:'))
        notify = body(C, 'static void ks999_notifyPublishTimePreferencesChanged(')
        self.assertIn('dispatch_async(dispatch_get_main_queue()', notify)
        self.assertIn('postNotificationName:KS999PublishTimePreferencesDidChangeNotification', notify)

    def test_native_rows_identity_abi_order_and_card(self):
        opening = body(S, 'void ks999_openSettings(')
        optional = body(S, 'static BOOL ks999_addOptionalPublishTimeSettings(')
        self.assertNotIn('!ks999_publishTimeNativeABI()', opening)
        self.assertIn('!ks999_publishTimeNativeABI()', optional)
        abi = body(S, 'static BOOL ks999_publishTimeMethodABI(')
        for token in ('method_getTypeEncoding(method)', 'signature.numberOfArguments', 'signature.methodReturnType[0]', 'getArgumentTypeAtIndex:'):
            self.assertIn(token, abi)
        legacy = ('splash', 'bottomBar', 'featuredAdFilter', 'commentInputHidden', 'hotEntryHidden')
        positions = [opening.index('KSSettingItem *' + name + 'Item =') for name in legacy]
        self.assertEqual(positions, sorted(positions))
        self.assertLess(optional.index('KSSettingItem *publishTimeItem ='), optional.index('KSSettingItem *publishTimeColorItem ='))
        self.assertEqual(opening.count('ks999_makeNativeSettingCell('), 5)
        self.assertEqual(optional.count('ks999_makeNativeSettingCell('), 2)
        self.assertIn('ks999_makeNativeSetting(@"显示具体发布时间", KS999PublishTimeEnabledKey, YES)', optional)
        self.assertIn('ks999_makeNativeSetting(@"时间颜色", KS999PublishTimeColorKey, NO)', optional)
        self.assertIn('publishTimeColorItem.lastInCard = YES;', optional)
        self.assertIn('publishTimeColorCell.baseSettingItem != publishTimeColorItem', optional)
        for name in ('publishTime', 'publishTimeColor'):
            self.assertIn('!isfinite(' + name + 'Height) || ' + name + 'Height <= 0', optional)
        change = body(S, '- (void)settingItemCell:')
        for token in ('!NSThread.isMainThread', 'cell != self.publishTimeCell', 'sender != cell.rightSwitch',
                      '[item.settingKey isEqualToString:KS999PublishTimeEnabledKey]', 'ks999_setPublishTimeEnabled(sender.isOn);'):
            self.assertIn(token, change)

    def test_optional_failures_do_not_abort_legacy_page(self):
        opening = body(S, 'void ks999_openSettings(')
        optional = body(S, 'static BOOL ks999_addOptionalPublishTimeSettings(')
        self.assertIn('BOOL hasPublishTimeSettings = ks999_addOptionalPublishTimeSettings(page);', opening)
        self.assertNotRegex(opening, r'if\s*\([^\n]*(?:hasPublishTimeSettings|publishTimeNativeABI)')
        self.assertIn('hotEntryHiddenItem.lastInCard = !hasPublishTimeSettings;', opening)
        self.assertIn('hotEntryHiddenItem.cardShowsSeparator = hasPublishTimeSettings;', opening)
        self.assertIn('[navigation pushViewController:page animated:YES];', opening)
        self.assertLess(optional.index('!ks999_publishTimeNativeABI()'), optional.index('ks999_makeNativeSetting('))
        for row in ('publishTime', 'publishTimeColor'):
            self.assertIn(f'if (![{row}Item isKindOfClass:itemClass]) return NO;', optional)
            self.assertLess(optional.index(f'if (![{row}Item isKindOfClass:itemClass]) return NO;'),
                            optional.index(f'{row}Item.image ='))
        self.assertIn('!ks999_validNativeSwitchCell(publishTimeCell, publishTimeItem)', optional)
        self.assertLess(optional.index('publishTimeColorCell.baseSettingItem != publishTimeColorItem'),
                        optional.index('CGFloat publishTimeHeight'))
        # Both item failures, switch/color identity failures and heights bail out
        # before publishing either optional view into the already valid page.
        commit = optional.index('page.publishTimeCell = publishTimeCell;')
        self.assertEqual(optional.count('return NO;'), 5)
        self.assertLess(optional.rindex('return NO;'), commit)
        self.assertLess(commit, optional.index('return YES;'))
        view = body(S, '- (void)viewDidLoad')
        layout = body(view, 'if (self.publishTimeCell && self.publishTimeColorRow')
        for token in ('isfinite(self.publishTimeHeight)', 'self.publishTimeHeight > 0'):
            self.assertIn(token, view[:view.index('[rows addObject:self.publishTimeCell]')])
        self.assertIn('[rows addObject:self.publishTimeCell];', layout)
        self.assertIn('[rows addObject:self.publishTimeColorRow];', layout)
        self.assertIn('[self.publishTimeCell.heightAnchor constraintEqualToConstant:self.publishTimeHeight].active = YES;', layout)
        self.assertNotRegex(view, r'@\[[^\]]*self\.publishTime(?:Cell|ColorRow)')

    def test_owned_picker_alpha_guard_and_swatch(self):
        opening = body(S, '- (void)ks999_openPublishTimeColor:')
        for token in ('!NSThread.isMainThread', 'sender != self.publishTimeColorRow', 'sender.nativeCell.baseSettingItem != sender.item',
                      'navigation.topViewController != self', 'navigation.transitionCoordinator', 'self.presentedViewController',
                      '@available(iOS 14.0, *)', 'picker.supportsAlpha = YES;', 'picker.delegate = self;'):
            self.assertIn(token, opening)
        select = body(S, '- (void)colorPickerViewControllerDidSelectColor:')
        self.assertLess(select.index('ks999_ownsPublishTimePicker:'), select.index('ks999_setPublishTimeColor('))
        refresh = body(S, '- (void)ks999_refreshPublishTimeSettings')
        for token in ('!NSThread.isMainThread', 'row.swatch.backgroundColor = color;', 'row.accessibilityValue = hex;'):
            self.assertIn(token, refresh)


# Independent specification model: no Objective-C execution is claimed.
def model_hex(components):
    if not isinstance(components, tuple) or len(components) != 4:
        return None
    if any(type(x) not in (int, float) or not math.isfinite(x) or not 0 <= x <= 1 for x in components):
        return None
    return '#' + ''.join(f'{math.floor(x * 255 + .5):02X}' for x in components)


def model_decode(value):
    if not isinstance(value, str) or not re.fullmatch(r'#[0-9a-fA-F]{8}', value):
        return None
    return tuple(int(value[i:i + 2], 16) / 255 for i in (1, 3, 5, 7))


class IndependentPureModel(unittest.TestCase):
    def test_optional_failure_matrix_preserves_legacy_order_and_tail(self):
        # Specification-only model; not native factory execution.
        legacy = ('splash', 'bottomBar', 'featuredAdFilter', 'commentInputHidden', 'hotEntryHidden')
        for mask in range(128):
            # ABI, both items, switch/color identity and both positive heights.
            available = all(mask & (1 << bit) for bit in range(7))
            rows = legacy + (('publishTime', 'publishTimeColor') if available else ())
            self.assertEqual(rows[:5], legacy)
            self.assertEqual(len(rows), 7 if mask == 127 else 5)
            self.assertEqual(rows[-1], 'publishTimeColor' if available else 'hotEntryHidden')
            self.assertEqual(not available, rows[-1] == 'hotEntryHidden')

    def test_invalid_colors_never_replace_valid(self):
        saved = '#12345678'
        for bad in (None, 'red', (), (1, 1, 1), (math.nan, 0, 0, 1), (0, math.inf, 0, 1),
                    (0, 0, -math.inf, 1), (0, 0, 0, math.nan), (-.001, 0, 0, 1), (0, 0, 0, 1.001), (True, 0, 0, 1)):
            self.assertIsNone(model_hex(bad))
            candidate = model_hex(bad)
            persisted = candidate if candidate is not None else saved
            self.assertEqual(persisted, saved)

    def test_strict_malformed_strings(self):
        for bad in (None, 123, '#123456', '#123456789', '12345678', '#12GG5678', '#1234567 ', '#12345678\n', ' #12345678'):
            self.assertIsNone(model_decode(bad), repr(bad))
        self.assertEqual(model_decode('#aAbB00fF'), (170/255, 187/255, 0, 1))

    def test_alpha_roundtrip_all_byte_values_and_default(self):
        self.assertEqual(model_hex((1, 1, 1, .85)), '#FFFFFFD9')
        for byte in range(256):
            value = (byte / 255,) * 4
            self.assertEqual(model_decode(model_hex(value)), value)


if __name__ == '__main__':
    unittest.main(verbosity=2)
