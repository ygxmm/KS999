#!/usr/bin/env python3
"""Source contracts for the long-press share-save preference and its native row."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
HEADER = (ROOT / "Sources/KS999Config.h").read_text(encoding="utf-8")
CONFIG = (ROOT / "Sources/KS999Config.m").read_text(encoding="utf-8")
SETTINGS = (ROOT / "Sources/KS999SettingsController.m").read_text(encoding="utf-8")


def body(source, signature):
    start = source.index("{", source.index(signature))
    depth = 0
    tokens = re.finditer(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\\*[\\s\\S]*?\\*/|[{}]', source[start:])
    for token in tokens:
        if token.group() == "{":
            depth += 1
        elif token.group() == "}":
            depth -= 1
            if depth == 0:
                return source[start + 1:start + token.start()]
    raise AssertionError("Unterminated body: " + signature)


GET = body(CONFIG, "BOOL ks999_isShareSaveEnabled(")
SET = body(CONFIG, "void ks999_setShareSaveEnabled(")
ADD = body(SETTINGS, "static BOOL ks999_addOptionalShareSaveSettings(")
OPEN = body(SETTINGS, "void ks999_openSettings(")
CHANGE = body(SETTINGS, "- (void)settingItemCell:")


class ShareSaveContracts(unittest.TestCase):
    def test_fixed_public_interface_and_values(self):
        for declaration in (
            'NSString *const KS999ShareSaveEnabledKey;',
            'NSNotificationName const KS999ShareSaveDidChangeNotification;',
            'BOOL ks999_isShareSaveEnabled(void);',
            'void ks999_setShareSaveEnabled(BOOL enabled);',
        ):
            self.assertIn("FOUNDATION_EXPORT " + declaration, HEADER)
        self.assertIn('NSString *const KS999ShareSaveEnabledKey = @"com.ygxmm.ks999.share_save_original";', CONFIG)
        self.assertIn('NSNotificationName const KS999ShareSaveDidChangeNotification = @"com.ygxmm.ks999.share_save_changed";', CONFIG)

    def test_read_is_default_off_without_writing(self):
        self.assertIn('boolForKey:KS999ShareSaveEnabledKey', GET)
        self.assertNotIn('setBool:', GET)
        self.assertNotIn('registerDefaults', GET + SET + ADD + OPEN)

    def test_write_is_main_thread_synchronous_and_ordered(self):
        self.assertIn('NSThread.isMainThread', SET)
        self.assertIn('dispatch_sync(dispatch_get_main_queue()', SET)
        self.assertNotIn('dispatch_async', SET)
        write = SET.index('setBool:enabled forKey:KS999ShareSaveEnabledKey')
        notify = SET.index('postNotificationName:KS999ShareSaveDidChangeNotification')
        self.assertLess(write, notify)

    def test_native_card_has_identity_height_and_accessibility_contracts(self):
        for contract in (
            'ks999_makeNativeSetting(@"长按分享下载原画", KS999ShareSaveEnabledKey, YES)',
            '[item.settingKey isEqualToString:KS999ShareSaveEnabledKey]',
            'item.currentValue = @(ks999_isShareSaveEnabled());',
            'item.firstInCard = YES;',
            'item.lastInCard = YES;',
            'item.cardShowsSeparator = NO;',
            'ks999_validNativeSwitchCell(cell, item)',
            '[cell.class cellHeightWithItem:item]',
            '!isfinite(height) || height <= 0',
            'cell.delegate = page;',
            'page.shareSaveItem = item;',
            'page.shareSaveCell = cell;',
            'page.shareSaveHeight = height;',
            '@"不依赖原下载按钮；长按分享显示原生保存滑选条，优先最高画质和同档最高码率；私密、付费或服务端明确拒绝的作品仍不保存。"',
        ):
            self.assertIn(contract, ADD)
        self.assertIn('ks999_addOptionalShareSaveSettings(page);', OPEN)
        self.assertIn('ks999_makeSettingsGroupTitle(@"作品下载")', body(SETTINGS, '- (void)viewDidLoad'))

    def test_switch_callback_rejects_wrong_sender_and_identity(self):
        first_write = CHANGE.index('item.currentValue =')
        for guard in (
            '!NSThread.isMainThread',
            '!cell',
            '![sender isKindOfClass:UISwitch.class]',
            'cell != self.shareSaveCell',
            '!ks999_validNativeSwitchCell(cell, item)',
            'sender != cell.rightSwitch',
            '![item.settingKey isKindOfClass:NSString.class]',
        ):
            self.assertLess(CHANGE.index(guard), first_write)
        branch = CHANGE[CHANGE.index('} else if (cell == self.shareSaveCell'):]
        for identity in (
            'cell == self.shareSaveCell',
            'sender == self.shareSaveCell.rightSwitch',
            'item == self.shareSaveItem',
            '[item.settingKey isEqualToString:KS999ShareSaveEnabledKey]',
        ):
            self.assertLess(branch.index(identity), branch.index('item.currentValue ='))
        self.assertLess(branch.index('ks999_setShareSaveEnabled(sender.isOn);'), branch.index('item.currentValue =') + 200)


if __name__ == '__main__':
    unittest.main(verbosity=2)
