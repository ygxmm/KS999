"""Source contracts for the independent caption preference and optional native row."""
from pathlib import Path
import unittest

SOURCES = Path(__file__).resolve().parents[1] / 'Sources'
HEADER = (SOURCES / 'KS999Config.h').read_text()
CONFIG = (SOURCES / 'KS999Config.m').read_text()
UI = (SOURCES / 'KS999SettingsController.m').read_text()


def body(source, signature):
    return source.split(signature, 1)[1].split('\n}', 1)[0]


class CaptionSettings(unittest.TestCase):
    def test_read_only_default_off_and_independent_snapshot(self):
        for declaration in ('NSString *const KS999CaptionCleanupKey;',
                            'BOOL ks999_isCaptionCleanupEnabled(void);',
                            'void ks999_setCaptionCleanupEnabled(BOOL enabled);'):
            self.assertIn('FOUNDATION_EXPORT ' + declaration, HEADER)
        self.assertEqual(CONFIG.count('@"com.ygxmm.ks999.caption_cleanup"'), 1)
        self.assertIn('static atomic_bool ks999_captionCleanupPreferenceCache;', CONFIG)
        load = body(CONFIG, 'static void ks999_loadCaptionCleanupPreference(')
        read = body(CONFIG, 'BOOL ks999_isCaptionCleanupEnabled(')
        write = body(CONFIG, 'void ks999_setCaptionCleanupEnabled(')
        self.assertIn('dispatch_once(&ks999_captionCleanupPreferenceOnce', load)
        self.assertIn('BOOL enabled = [NSUserDefaults.standardUserDefaults boolForKey:KS999CaptionCleanupKey];', load)
        publish = 'atomic_store(&ks999_captionCleanupPreferenceCache, enabled);'
        self.assertIn(publish, load)
        self.assertIn('ks999_loadCaptionCleanupPreference();', read)
        self.assertIn('return atomic_load(&ks999_captionCleanupPreferenceCache);', read)
        self.assertNotRegex(load + read, r'setBool:|setObject:|registerDefaults|ks999_set')
        persist = write.index('setBool:enabled forKey:KS999CaptionCleanupKey')
        self.assertLess(write.index('ks999_loadCaptionCleanupPreference();'), persist)
        self.assertLess(persist, write.index(publish))
        self.assertNotRegex(load + read + write, r'Notification|refresh|dispatch_async|KS999(?!CaptionCleanup)\w+Key')

    def test_optional_native_row_preserves_card_tail(self):
        opening = body(UI, 'void ks999_openSettings(')
        self.assertEqual(opening.count('\n    ks999_addOptionalCaptionCleanupSettings(page);'), 1)
        build = body(UI, 'static BOOL ks999_addOptionalCaptionCleanupSettings(')
        self.assertIn('!ks999_nativeSettingRowABI()', build)
        self.assertIn('@catch', build)
        self.assertIn('ks999_makeScopeRow(', build)
        self.assertEqual(UI.count('@"文案去除 #话题和 @提及"'), 1)
        self.assertIn('KS999CaptionCleanupKey', build)
        self.assertIn('ks999_isCaptionCleanupEnabled()', build)
        self.assertLess(build.index('cell.delegate != page'), build.index('page.captionCleanupCell = cell;'))
        row = body(UI, 'static KSSettingItemCell *ks999_makeScopeRow(')
        for token in ('ks999_makeNativeSetting(title, key, YES)', 'item.currentValue = @(selected);',
                      'item.lastInCard = NO;', 'item.cardShowsSeparator = YES;',
                      '!ks999_validNativeSwitchCell(cell, item)', '!isfinite(height) || height <= 0'):
            self.assertIn(token, row)
        layout = body(UI, '- (void)viewDidLoad')
        self.assertRegex(layout, r'if \(self.captionCleanupCell\)\s*\[rows insertObject:self.captionCleanupCell atIndex:\+\+anchor\];')
        self.assertLess(layout.index('self.aiPair.featuredCell'), layout.index('self.captionCleanupCell'))
        self.assertLess(layout.index('self.captionCleanupCell'), layout.index('initWithArrangedSubviews:rows'))

    def test_only_exact_switch_callback_writes_without_refresh(self):
        callback = body(UI, '- (void)settingItemCell:')
        self.assertIn('cell != self.captionCleanupCell', callback)
        branch = callback.split('} else if (cell == self.captionCleanupCell', 1)[1]
        guards, actions = branch.split('{', 1)
        for token in ('sender == self.captionCleanupCell.rightSwitch', 'item == self.captionCleanupItem',
                      'cell.delegate == self', '[item.settingKey isEqualToString:KS999CaptionCleanupKey]'):
            self.assertIn(token, guards)
        self.assertEqual(UI.count('ks999_setCaptionCleanupEnabled('), 1)
        self.assertEqual(actions.split('}', 1)[0].strip().splitlines(), [
            'item.currentValue = @(sender.isOn);', '        ks999_setCaptionCleanupEnabled(sender.isOn);'])

    def test_uses_only_caption_subclass_and_original_once(self):
        main = (SOURCES.parent / 'Hooks/KS999Main.xm').read_text()
        code = (SOURCES / 'KS999Caption.m').read_text()
        self.assertEqual(main.count('ks999_installCaptionHooks();'), 1)
        self.assertEqual(code.count('MSHookMessageEx('), 1)
        install = body(code, 'BOOL ks999_installCaptionHooks(')
        for token in ('objc_lookUpClass("KSSlideCaptionRichLabel")', 'class_getSuperclass(cls) != base',
                      'strcmp(types, "v24@0:8@16")', 'if (captionLabel)', 'MSHookMessageEx(cls, setter,'):
            self.assertIn(token, install)
        apply = body(code, 'static void setCaption(')
        self.assertEqual(apply.count('originalCaption('), 1)
        self.assertIn('object_getClass(label) == captionLabel', apply)
        self.assertIn('ks999_isCaptionCleanupEnabled()', apply)
        self.assertIn('[value isKindOfClass:topic]', code)
        self.assertIn('[value isKindOfClass:mention]', code)
        self.assertIn('[input mutableCopy]', code)
        self.assertIn('rangeOfComposedCharacterSequencesForRange:', code)
        self.assertNotRegex(code, r'setCaption:|setText:|setHidden:|NSRegularExpression|valueForKey:|subviews')


if __name__ == '__main__':
    unittest.main()
