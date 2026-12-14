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
PAGE = (ROOT / 'Sources/KS999PublishTimeSettingsController.m').read_text()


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
        self.assertIn('"#FFFFFFD9", 9, &parsed', load)
        self.assertNotRegex(load, r'setBool:|setObject:|registerDefaults')
        for sig in ('BOOL ks999_isPublishTimeEnabled(', 'UIColor *ks999_publishTimeColor(', 'NSString *ks999_publishTimeColorHex('):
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
        decode = body(C, 'static BOOL ks999_parsePublishTimeColor(')
        for token in ('isKindOfClass:NSString.class', 'NSASCIIStringEncoding allowLossyConversion:NO',
                      'trimmed.length < 6 || trimmed.length > 9',
                      'ks999_timeColorCodeParse(ascii.bytes, ascii.length, parsed)'):
            self.assertIn(token, decode)
        self.assertNotIn('NSScanner', decode)
        self.assertNotRegex(decode, r'setObject:|setBool:')

    def test_setters_persist_before_cache_and_main_notification(self):
        for sig, write, cache in (
            ('void ks999_setPublishTimeEnabled(', 'setBool:enabled forKey:KS999PublishTimeEnabledKey', 'ks999_publishTimeEnabledCache = enabled;'),
            ('static BOOL ks999_commitPublishTimeColor(', 'setObject:hex forKey:KS999PublishTimeColorKey', 'ks999_publishTimeColorCache = canonicalColor;')):
            setter = body(C, sig)
            self.assertIn('@synchronized (ks999_publishTimePreferenceLock())', setter)
            self.assertLess(setter.index(write), setter.index(cache))
            self.assertLess(setter.index(cache), setter.index('ks999_notifyPublishTimePreferencesChanged();'))
        legacy = body(C, 'void ks999_setPublishTimeColor(')
        self.assertLess(legacy.index('if (!hex) return;'), legacy.index('ks999_setPublishTimeColorHex(hex);'))
        self.assertEqual(C.count('setObject:hex forKey:KS999PublishTimeColorKey'), 1)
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
        self.assertEqual(opening.count('ks999_makeNativeSettingCell('), 5)
        self.assertEqual(optional.count('ks999_makeNativeSettingCell('), 1)
        self.assertIn('ks999_makeNativeSetting(@"发布时间", @"com.ygxmm.ks999.publish-time-settings", NO)', optional)
        self.assertIn('publishTimeItem.lastInCard = YES;', optional)
        self.assertIn('publishTimeCell.baseSettingItem != publishTimeItem', optional)
        self.assertNotIn('ks999_setPublishTimeEnabled', S)

    def test_optional_failures_do_not_abort_legacy_page(self):
        opening = body(S, 'void ks999_openSettings(')
        optional = body(S, 'static BOOL ks999_addOptionalPublishTimeSettings(')
        self.assertIn('BOOL hasPublishTimeSettings = ks999_addOptionalPublishTimeSettings(page);', opening)
        self.assertNotRegex(opening, r'if\s*\([^\n]*(?:hasPublishTimeSettings|publishTimeNativeABI)')
        self.assertIn('hotEntryHiddenItem.lastInCard = !hasPublishTimeSettings;', opening)
        self.assertIn('hotEntryHiddenItem.cardShowsSeparator = hasPublishTimeSettings;', opening)
        self.assertIn('[navigation pushViewController:page animated:YES];', opening)
        commit = optional.index('page.publishTimeRow = row;')
        self.assertLess(optional.rindex('return NO;'), commit)
        self.assertLess(optional.index('publishTimeCell.baseSettingItem != publishTimeItem'), optional.index('CGFloat publishTimeHeight'))
        self.assertIn('!isfinite(publishTimeHeight) || publishTimeHeight <= 0', optional)
        view = body(S, '- (void)viewDidLoad')
        self.assertIn('[rows addObject:self.publishTimeRow];', body(view, 'if (self.publishTimeRow)'))
        self.assertNotRegex(view, r'@\[[^\]]*self\.publishTime')

    def test_independent_page_replaces_picker_and_has_guarded_save(self):
        self.assertNotIn('UIColorPicker', S + PAGE)
        # This page remains pushed; only the featured-limit editor has prompts.
        self.assertNotIn('presentViewController:', PAGE)
        self.assertEqual(S.count('presentViewController:'), 2)
        self.assertNotIn('[UIWindow new]', S + PAGE)
        self.assertIn('UIKeyboardTypeASCIICapable', PAGE)
        self.assertIn('@"#RRGGBB 或 #RRGGBBAA"', PAGE)
        save = body(PAGE, '- (void)ks999_saveCode:')
        self.assertLess(save.index('ks999_isCurrentPage'), save.index('ks999_setPublishTimeColorHex(draft)'))
        self.assertLess(save.index('ks999_publishTimeColorForHex(draft)'), save.index('ks999_setPublishTimeColorHex(draft)'))
        self.assertLess(save.index('ks999_setPublishTimeColorHex(draft)'), save.index('ks999_refreshCommittedColor'))
        self.assertIn('self.codeField.text = self.committedHex;', save)
        refresh = body(PAGE, '- (void)ks999_refreshCommittedColor')
        self.assertIn('if (!self.draftDirty && !self.codeField.isFirstResponder)', refresh)
        self.assertIn('self.preview.textColor = color;', refresh)
        self.assertIn('self.swatch.backgroundColor = color;', refresh)
        opened = body(PAGE, 'BOOL ks999_openPublishTimeSettings(')
        for token in ('navigation.topViewController != owner', '!owner.viewIfLoaded.window',
                      'navigation.transitionCoordinator', 'owner.presentedViewController',
                      '[navigation pushViewController:page animated:YES];'):
            self.assertIn(token, opened)



# Independent specification model: no Objective-C execution is claimed.
def model_hex(components):
    if not isinstance(components, tuple) or len(components) != 4:
        return None
    if any(type(x) not in (int, float) or not math.isfinite(x) or not 0 <= x <= 1 for x in components):
        return None
    return '#' + ''.join(f'{math.floor(x * 255 + .5):02X}' for x in components)


def model_decode(value):
    if not isinstance(value, str):
        return None
    value = value.strip()
    value = value[1:] if value.startswith('#') else value
    if not re.fullmatch(r'[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?', value):
        return None
    value += 'FF' if len(value) == 6 else ''
    return tuple(int(value[i:i + 2], 16) / 255 for i in (0, 2, 4, 6))


class IndependentPureModel(unittest.TestCase):
    def test_optional_failure_matrix_preserves_legacy_order_and_tail(self):
        # Specification-only model; not native factory execution.
        legacy = ('splash', 'bottomBar', 'featuredAdFilter', 'commentInputHidden', 'hotEntryHidden')
        for mask in range(16):
            # ABI, both items, switch/color identity and both positive heights.
            available = all(mask & (1 << bit) for bit in range(4))
            rows = legacy + (('publishTime',) if available else ())
            self.assertEqual(rows[:5], legacy)
            self.assertEqual(len(rows), 6 if mask == 15 else 5)
            self.assertEqual(rows[-1], 'publishTime' if available else 'hotEntryHidden')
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
        for bad in (None, 123, '#12345', '#123456789', '0x123456', '#12GG5678', '#1234567 ', '#12345678tail', '12 3456'):
            self.assertIsNone(model_decode(bad), repr(bad))
        self.assertEqual(model_decode('#aAbB00fF'), (170/255, 187/255, 0, 1))
        self.assertEqual(model_decode('  aabb00\n'), (170/255, 187/255, 0, 1))

    def test_alpha_roundtrip_all_byte_values_and_default(self):
        self.assertEqual(model_hex((1, 1, 1, .85)), '#FFFFFFD9')
        for byte in range(256):
            value = (byte / 255,) * 4
            self.assertEqual(model_decode(model_hex(value)), value)


if __name__ == '__main__':
    unittest.main(verbosity=2)
