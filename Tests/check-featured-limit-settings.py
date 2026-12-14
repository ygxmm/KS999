#!/usr/bin/env python3
"""Local source contracts for the featured video day-limit settings row."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / 'Sources/KS999SettingsController.m').read_text()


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
                raise AssertionError('missing implementation body: ' + signature)
            if semicolon < 0 or start < semicolon:
                break
            occurrence = source.find(signature, occurrence + len(signature))
            if occurrence < 0:
                raise AssertionError('missing implementation body: ' + signature)
    depth = 0
    for token in re.finditer(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/|[{}]', source[start:]):
        if token.group() == '{':
            depth += 1
        elif token.group() == '}':
            depth -= 1
            if depth == 0:
                return source[start + 1:start + token.start()]
    raise AssertionError('unterminated ' + signature)


class FeaturedVideoLimitSettingsContracts(unittest.TestCase):
    def test_optional_native_type2_card_is_independent(self):
        factory = body(SOURCE, 'static BOOL ks999_addOptionalFeaturedVideoLimitSettings(')
        for token in (
            '!NSThread.isMainThread', '!ks999_publishTimeNativeABI()',
            'ks999_featuredVideoDays()', 'KS999FeaturedVideoDaysKey',
            'item.settingItemType = 2;', 'ks999_makeNativeSettingCell(item, nil)',
            'cell.baseSettingItem != item', '!isfinite(height) || height <= 0',
            'item.firstInCard = YES;', 'item.lastInCard = YES;',
            'UIAccessibilityTraitButton', 'accessibilityValue',
            '__weak KS999SettingsController *weakPage',
            '__weak KS999HomeChannelRow *weakRow',
            '[row addTarget:row action:@selector(ks999_handleTap)',
            'page.featuredVideoLimitRow = row;', '@catch (__unused NSException *exception)',
        ):
            self.assertIn(token, factory)
        self.assertNotIn('rightSwitch', factory)
        self.assertNotIn('@interface KS999FeaturedVideoLimitRow', SOURCE)
        opening = body(SOURCE, 'void ks999_openSettings(')
        self.assertEqual(opening.count('ks999_addOptionalFeaturedVideoLimitSettings(page);'), 1)
        self.assertNotRegex(opening, r'if\s*\([^\n]*ks999_addOptionalFeaturedVideoLimitSettings')

    def test_card_is_after_home_channel_and_before_about(self):
        view = body(SOURCE, '- (void)viewDidLoad {')
        self.assertIn('if (self.featuredVideoLimitRow)', view)
        self.assertIn('[group addArrangedSubview:self.featuredVideoLimitRow];', view)
        self.assertLess(view.index('[group addArrangedSubview:self.homeChannelRow];'),
                        view.index('[group addArrangedSubview:self.featuredVideoLimitRow];'))
        self.assertLess(view.index('[group addArrangedSubview:self.featuredVideoLimitRow];'),
                        view.index('ks999_makeAboutGroup('))
        title = body(SOURCE, 'static NSString *ks999_featuredVideoLimitSummary(')
        self.assertIn('days == 0 ? @"关闭"', title)
        self.assertIn('@"近 %lu 天"', title)
        self.assertIn('@"精选视频时限（%@）"', SOURCE)

    def test_number_input_uses_parent_parser_and_cancel_is_noop(self):
        editor = body(SOURCE, '- (BOOL)ks999_openFeaturedVideoLimitEditor:')
        for token in (
            'UIKeyboardTypeNumberPad', '单位：天', '输入 0 关闭',
            '保存后精选生效', '2147483647', 'actionWithTitle:@"取消"',
            'actionWithTitle:@"保存"', 'handler:nil', '[alert addAction:cancel]',
            '[alert addAction:save]', 'save.enabled = ks999_parseFeaturedVideoDays',
            'ks999_parseFeaturedVideoDays(input.text ?: @"", &days)',
            'if (!ks999_setFeaturedVideoDays(days))',
        ):
            self.assertIn(token, editor)
        self.assertLess(editor.index('ks999_parseFeaturedVideoDays(input.text'),
                        editor.index('ks999_setFeaturedVideoDays(days)'))
        self.assertLess(editor.index('ks999_setFeaturedVideoDays(days)'),
                        editor.index('ks999_refreshFeaturedVideoLimitRow:row'))
        changed = body(SOURCE, '- (void)ks999_featuredVideoLimitInputChanged:')
        self.assertIn('self.featuredVideoLimitSaveAction.enabled = valid;', changed)
        self.assertIn('请输入不超过 2147483647 的纯整数天数', changed)

    def test_activation_and_callbacks_validate_page_row_and_cell_binding(self):
        current = body(SOURCE, '- (BOOL)ks999_isCurrentFeaturedVideoLimitRow:')
        for token in (
            '!NSThread.isMainThread', 'sender != self.featuredVideoLimitRow',
            'sender.window != self.viewIfLoaded.window',
            '[sender isDescendantOfView:self.scrollView]',
            'sender.nativeCell.baseSettingItem != sender.item',
            'sender.item.settingKey isEqualToString:KS999FeaturedVideoDaysKey',
            'navigation.topViewController == self',
            '!self.isBeingDismissed', '!self.isMovingFromParentViewController',
        ):
            self.assertIn(token, current)
        editor = body(SOURCE, '- (BOOL)ks999_openFeaturedVideoLimitEditor:')
        self.assertIn('navigation.transitionCoordinator', editor)
        self.assertIn('self.presentedViewController', editor)
        changed = body(SOURCE, '- (void)ks999_featuredVideoLimitInputChanged:')
        self.assertIn('sender != self.featuredVideoLimitTextField', changed)
        self.assertIn('self.presentedViewController != self.featuredVideoLimitAlert', changed)
        self.assertIn('__weak typeof(self) weakPage = self;', editor)
        self.assertIn('__weak KS999HomeChannelRow *weakRow = sender;', editor)

    def test_success_refreshes_visible_and_accessible_value_failure_is_visible(self):
        refresh = body(SOURCE, '- (void)ks999_refreshFeaturedVideoLimitRow:')
        for token in (
            'row.item.title = ks999_featuredVideoLimitTitle(days);',
            'row.item.currentValue = @(days);', '[row.nativeCell updateUIWithItem:row.item]',
            'row.accessibilityLabel = row.item.title;',
            'row.accessibilityValue = ks999_featuredVideoLimitSummary(days);',
            'row.accessibilityHint',
        ):
            self.assertIn(token, refresh)
        failure = body(SOURCE, '- (void)ks999_showFeaturedVideoLimitSaveFailureForRow:')
        self.assertIn('@"保存失败"', failure)
        self.assertIn('@"精选视频时限未能保存，当前设置未更新。请稍后重试。"', failure)
        self.assertIn('dispatch_async(dispatch_get_main_queue()', failure)

    def test_only_the_save_action_writes_this_preference(self):
        self.assertEqual(SOURCE.count('ks999_setFeaturedVideoDays('), 1)
        self.assertNotIn('KS999FeaturedVideoLimitRow : UIControl', SOURCE)
        self.assertNotIn('KS999FeaturedVideoDaysPreferencesDidChangeNotification', SOURCE)


if __name__ == '__main__':
    unittest.main()
