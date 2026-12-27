#!/usr/bin/env python3
"""Read-only source contracts for the fourth native row, not UIKit/runtime tests."""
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
    # Skip literals/comments so braces there cannot terminate a function early.
    tokens = re.finditer(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/|[{}]', source[start:])
    for token in tokens:
        if token.group() == "{":
            depth += 1
        elif token.group() == "}":
            depth -= 1
            if depth == 0:
                return source[start + 1:start + token.start()]
    raise AssertionError("Unterminated body: " + signature)


OPEN = body(SETTINGS, "void ks999_openSettings(")
CHANGE = body(SETTINGS, "- (void)settingItemCell:")
LOAD = body(CONFIG, "static void ks999_loadCommentInputHiddenPreference(")
GET = body(CONFIG, "BOOL ks999_isCommentInputHiddenEnabled(")
SET = body(CONFIG, "void ks999_setCommentInputHiddenEnabled(")
ROWS = ("splash", "bottomBar", "featuredAdFilter", "commentInputHidden", "hotEntryHidden")
LEGACY_ROWS = ROWS
OPTIONAL = body(SETTINGS, "static BOOL ks999_addOptionalPublishTimeSettings(")
CARD_ROWS = ROWS + ("publishTime",)


class CommentHideContracts(unittest.TestCase):
    def test_public_interface_preserves_keys_and_adds_optional_preferences(self):
        keys = dict(re.findall(r'NSString \*const (KS999\w+Key) = @"([^"]+)";', CONFIG))
        self.assertEqual(keys, {
            "KS999SplashAdRemovalKey": "com.ygxmm.ks999.remove_splash_ads",
            "KS999BottomBarTransparentKey": "com.ygxmm.ks999.bottom_bar_transparent",
            "KS999FeaturedAdFilterKey": "com.ygxmm.ks999.filter_featured_ads",
            "KS999CommentInputHiddenKey": "com.ygxmm.ks999.hide_comment_input_bar",
            "KS999HotEntryHiddenKey": "com.ygxmm.ks999.hide_hot_entry",
            "KS999PublishTimeEnabledKey": "com.ygxmm.ks999.show_publish_time",
            "KS999PublishTimeColorKey": "com.ygxmm.ks999.publish_time_color",
            "KS999FeaturedVideoDaysKey": "com.ygxmm.ks999.featured_video_days",
            "KS999LiveFilterModeKey": "com.ygxmm.ks999.live_filter_mode",
            "KS999AIFilterModeKey": "com.ygxmm.ks999.ai_filter_mode",
            "KS999CaptionCleanupKey": "com.ygxmm.ks999.caption_cleanup",
            "KS999AdFloatHiddenKey": "com.ygxmm.ks999.hide_ad_float",
            "KS999StartupMuteEnabledKey": "com.ygxmm.ks999.startup_mute",
            "KS999AutoScrollNextEnabledKey": "com.ygxmm.ks999.auto_scroll_next",
            "KS999CommercialPromotionHiddenKey": "com.ygxmm.ks999.hide_commercial_promotion",
            "KS999ShareSaveEnabledKey": "com.ygxmm.ks999.share_save_original",
        })
        for declaration in (
            "NSString *const KS999CommentInputHiddenKey;",
            "BOOL ks999_isCommentInputHiddenEnabled(void);",
            "void ks999_setCommentInputHiddenEnabled(BOOL enabled);",
        ):
            self.assertIn("FOUNDATION_EXPORT " + declaration, HEADER)

    def test_independent_once_atomic_cache_and_persistence(self):
        self.assertIn("static dispatch_once_t ks999_commentInputHiddenPreferenceOnce;", CONFIG)
        self.assertIn("static atomic_bool ks999_commentInputHiddenPreferenceCache;", CONFIG)
        self.assertIn("dispatch_once(&ks999_commentInputHiddenPreferenceOnce", LOAD)
        self.assertIn("boolForKey:KS999CommentInputHiddenKey", LOAD)
        self.assertIn("atomic_store(&ks999_commentInputHiddenPreferenceCache, enabled)", LOAD)
        self.assertIn("ks999_loadCommentInputHiddenPreference();", GET)
        self.assertIn("return atomic_load(&ks999_commentInputHiddenPreferenceCache);", GET)
        self.assertLess(SET.index("ks999_loadCommentInputHiddenPreference();"), SET.index("setBool:enabled"))
        self.assertLess(SET.index("setBool:enabled forKey:KS999CommentInputHiddenKey"), SET.index("atomic_store("))
        self.assertNotRegex(LOAD + GET + SET, r'KS999(?:SplashAdRemoval|BottomBarTransparent|FeaturedAdFilter)Key')

    def test_default_off_has_no_initialization_or_ui_writes(self):
        self.assertNotIn("registerDefaults", CONFIG + SETTINGS)
        self.assertNotIn("setBool:", LOAD + GET)
        self.assertNotRegex(CONFIG + SETTINGS, r'setBool:(?:NO|false|0)\b')
        self.assertNotRegex(OPEN, r'ks999_set\w+Enabled\(')
        self.assertIn("commentInputHiddenItem.currentValue = @(ks999_isCommentInputHiddenEnabled());", OPEN)
        self.assertNotIn("ks999_setPublishTimeEnabled", SETTINGS)
        self.assertNotIn("setBool:", body(CONFIG, "static void ks999_loadPublishTimePreferencesLocked("))
        self.assertEqual(SETTINGS.count("ks999_setCommentInputHiddenEnabled("), 1)

    def test_fourth_native_row_and_card_order(self):
        view = body(SETTINGS, "- (void)viewDidLoad")
        expected_cells = ["self." + row + "Cell" for row in LEGACY_ROWS]
        self.assertRegex(view, r'arrayWithArray:@\[\s*heading,\s*' +
                         r'\s*,\s*'.join(re.escape(cell) for cell in expected_cells) + r'\s*\]')
        optional_layout = body(view, 'if (self.publishTimeRow)')
        self.assertIn('[rows addObject:self.publishTimeRow];', optional_layout)
        positions = [OPEN.index("KSSettingItem *" + row + "Item =") for row in LEGACY_ROWS]
        self.assertEqual(positions, sorted(positions))
        self.assertIn('hotEntryHiddenItem.lastInCard = !hasPublishTimeSettings;', OPEN)
        self.assertIn('hotEntryHiddenItem.cardShowsSeparator = hasPublishTimeSettings;', OPEN)
        self.assertIn('ks999_makeNativeSetting(@"隐藏底部评论栏", KS999CommentInputHiddenKey, YES)', OPEN)
        self.assertIn('commentInputHiddenItem.image = ks999_systemIcon(@"eye.slash");', OPEN)
        for row in CARD_ROWS:
            source = OPTIONAL if row == 'publishTime' else OPEN
            self.assertIn(f"{row}Item.firstInCard = {'YES' if row == 'splash' else 'NO'};", source)
            if row != 'hotEntryHidden':
                self.assertIn(f"{row}Item.lastInCard = {'YES' if row == 'publishTime' else 'NO'};", source)
                self.assertIn(f"{row}Item.cardShowsSeparator = {'NO' if row == 'publishTime' else 'YES'};", source)
        self.assertIn('ks999_makeNativeSetting(@"发布时间", @"com.ygxmm.ks999.publish-time-settings", NO)', OPTIONAL)

    def test_all_objects_validated_before_native_height(self):
        valid = body(SETTINGS, 'static BOOL ks999_validNativeSwitchCell(')
        for contract in ('cellClass && itemClass', '[cell isKindOfClass:cellClass]',
                         '[item isKindOfClass:itemClass]', 'cell.baseSettingItem == item',
                         '[cell.rightSwitch isKindOfClass:UISwitch.class]'):
            self.assertIn(contract, valid)
        height_start = OPEN.index('CGFloat splashHeight')
        for row in LEGACY_ROWS:
            self.assertIn(f'if (![{row}Item isKindOfClass:itemClass]) return;', OPEN)
            self.assertIn(f'{row}Cell = ks999_makeNativeSettingCell({row}Item, nil);', OPEN)
            self.assertLess(OPEN.index(f'ks999_validNativeSwitchCell({row}Cell, {row}Item)'), height_start)
        self.assertIn('if (![publishTimeItem isKindOfClass:itemClass]) return NO;', OPTIONAL)
        self.assertLess(OPTIONAL.index('publishTimeCell.baseSettingItem != publishTimeItem'), OPTIONAL.index('CGFloat publishTimeHeight'))
        self.assertIn('publishTimeCell = ks999_makeNativeSettingCell(publishTimeItem, nil);', OPTIONAL)
        self.assertIn('publishTimeItem.settingItemType = 2;', OPTIONAL)

    def test_finite_positive_heights_constraints_and_delegates(self):
        view = body(SETTINGS, '- (void)viewDidLoad')
        for row in LEGACY_ROWS:
            self.assertIn(f'[{row}Cell.class cellHeightWithItem:{row}Item]', OPEN)
            self.assertIn(f'!isfinite({row}Height) || {row}Height <= 0', OPEN)
            self.assertIn(f'page.{row}Cell = {row}Cell;', OPEN)
            self.assertIn(f'page.{row}Height = {row}Height;', OPEN)
            self.assertIn(f'self.{row}Cell.translatesAutoresizingMaskIntoConstraints = NO;', view)
            self.assertIn(f'[self.{row}Cell.heightAnchor constraintEqualToConstant:self.{row}Height]', view)
            self.assertIn(f'{row}Cell.delegate = page;', OPEN)
        self.assertIn('[row.heightAnchor constraintEqualToConstant:publishTimeHeight]', OPTIONAL)

    def test_callback_rejects_bad_identity_before_writing(self):
        first_write = CHANGE.index("item.currentValue =")
        for guard in ("!NSThread.isMainThread", "!cell", "![sender isKindOfClass:UISwitch.class]",
                      '![cell isKindOfClass:NSClassFromString(@"KSSettingItemCell")]',
                      "cell != self.commentInputHiddenCell", "!ks999_validNativeSwitchCell(cell, item)",
                      "sender != cell.rightSwitch", "![item.settingKey isKindOfClass:NSString.class]"):
            self.assertLess(CHANGE.index(guard), first_write)
        branch = CHANGE[CHANGE.index("} else if (cell == self.commentInputHiddenCell"):]
        for identity in ("cell == self.commentInputHiddenCell", "sender == self.commentInputHiddenCell.rightSwitch",
                         "[item.settingKey isEqualToString:KS999CommentInputHiddenKey]"):
            self.assertLess(branch.index(identity), branch.index("item.currentValue ="))
        self.assertLess(branch.index("ks999_setCommentInputHiddenEnabled(sender.isOn);"),
                        branch.index("ks999_refreshCubeBottomBars();"))
        self.assertNotRegex(branch, r'ks999_set(?:SplashAdRemoval|BottomBarTransparent|FeaturedAdFilter)Enabled')
        self.assertEqual(CHANGE.count("ks999_refreshCubeBottomBars();"), 2)

    def test_accessibility_and_settings_only_scope(self):
        for contract in (
            'commentInputHiddenCell.accessibilityIdentifier = @"com.ygxmm.ks999.comment-input-hidden-row";',
            "commentInputHiddenCell.rightSwitch.accessibilityLabel = commentInputHiddenItem.title;",
            'commentInputHiddenCell.rightSwitch.accessibilityIdentifier = @"com.ygxmm.ks999.comment-input-hidden-switch";',
            'commentInputHiddenCell.rightSwitch.accessibilityHint = @"隐藏整条评论输入栏及旁边按钮，不删除评论数据。";',
        ):
            self.assertIn(contract, OPEN)
        self.assertNotRegex(CONFIG + SETTINGS, r'%hook|MSHookMessageEx|method_exchangeImplementations')
        self.assertNotRegex(OPEN + CHANGE, r'\.hidden\s*=|removeFromSuperview|removeObject|deleteComment')


if __name__ == "__main__":
    unittest.main(verbosity=2)
