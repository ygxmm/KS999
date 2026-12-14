#!/usr/bin/env python3
"""Settings-page source contracts and explicit fakes; no UIKit execution."""
from itertools import product
from pathlib import Path
import re
import unittest
from weakref import proxy

ROOT = Path(__file__).resolve().parents[1]
MAIN = (ROOT / 'Sources/KS999SettingsController.m').read_text()
HEADER = (ROOT / 'Sources/KS999HomeChannelSettingsController.h').read_text()
PAGE = (ROOT / 'Sources/KS999HomeChannelSettingsController.m').read_text()


def body(source, signature):
    pattern = re.escape(signature) if signature.rstrip().endswith('{') else re.escape(signature) + r'[^;{]*\{'
    match = re.search(pattern, source)
    if not match:
        raise AssertionError(signature)
    start, depth = match.end(), 1
    for token in re.finditer(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/|[{}]', source[start:]):
        if token.group() == '{':
            depth += 1
        elif token.group() == '}':
            depth -= 1
        if depth == 0:
            return source[start:start + token.start()]
    raise AssertionError('unclosed ' + signature)


def assert_absent(test, token, source):
    if token in source:
        test.fail(f'unexpected source token: {token}')


class DirectoryAndRefreshContracts(unittest.TestCase):
    def test_shared_cached_snapshot_is_used_before_first_frame(self):
        self.assertIn('#import "KS999HomeChannelDirectory.h"', PAGE)
        loaded = body(PAGE, '- (void)viewDidLoad {')
        self.assertIn('self.catalog = ks999_homeChannelCatalog() ?: @[];', loaded)
        self.assertIn('self.catalogConfirmed = self.catalog.count && ks999_homeChannelCatalogIsConfirmed();', loaded)
        appearing = body(PAGE, '- (void)viewWillAppear:')
        self.assertIn('ks999_updateCatalogFromSnapshot', appearing)
        self.assertNotIn('ks999_requestHomeChannelCatalog', appearing)

    def test_directory_notification_applies_only_valid_nonempty_differences(self):
        self.assertIn('KS999HomeChannelCatalogDidChangeNotification', PAGE)
        changed = body(PAGE, '- (void)ks999_catalogChanged:')
        self.assertIn('ks999_updateCatalogFromSnapshot', changed)
        update = body(PAGE, '- (void)ks999_updateCatalogFromSnapshot {')
        replace = body(update, 'if (latest.count && ![latest isEqualToArray:self.catalog])')
        self.assertRegex(replace, r'self.catalog = latest;\s+self.bindingsInvalidated = YES;')
        self.assertEqual(update.count('self.bindingsInvalidated = YES;'), 1)
        self.assertEqual(update.count('[self ks999_rebuildRows]'), 1)
        self.assertIn('if (self.bindingsInvalidated) [self ks999_rebuildRows];', update)
        self.assertNotIn('reloadSections:', PAGE)
        assert_absent(self, 'reloadData', PAGE)

    def test_equal_confirmation_notification_only_syncs_controls(self):
        update = body(PAGE, '- (void)ks999_updateCatalogFromSnapshot {')
        self.assertLess(update.index('self.catalogConfirmed = latest.count && ks999_homeChannelCatalogIsConfirmed();'),
                        update.index('if (latest.count && ![latest isEqualToArray:self.catalog])'))
        self.assertIn('[self ks999_syncVisibleSwitches]', update)
        sync = body(PAGE, '- (void)ks999_syncVisibleSwitches {')
        self.assertIn('[self ks999_readBack]', sync)
        read = body(PAGE, '- (void)ks999_readBack {')
        for token in ('[snapshot isEqualToArray:self.catalog]', 'ks999_homeChannelCatalogIsConfirmed()',
                      'ks999_isHomeChannelHidden(binding.channelID)', 'cell.rightSwitch.enabled = confirmed',
                      'binding.retryGesture.enabled = !confirmed', 'ks999_isHomeChannelSortHidden()',
                      'sortCell.rightSwitch.enabled = YES', 'binding.item.currentValue = @(value)',
                      'sort.item.currentValue = @(value)', '[cell.rightSwitch setOn:value animated:NO]',
                      '[sortCell.rightSwitch setOn:value animated:NO]'):
            self.assertIn(token, read)
        for forbidden in ('ks999_rebuildRows', 'ks999_requestHomeChannelCatalog', 'ks999_setHomeChannel'):
            self.assertNotIn(forbidden, sync + read)

    def test_stale_row_during_shrink_is_checked_before_reading_title_or_id(self):
        build = body(PAGE, '- (void)ks999_buildNativeRows {')
        self.assertLess(build.index('index < self.catalog.count'), build.index('self.catalog[index]'))
        for token in ('raw[@"title"]', 'raw[@"id"]', 'channelID:identifier index:index sort:NO',
                      '[newBindings addObject:binding]', 'newBindings.count != self.catalog.count'):
            self.assertIn(token, build)
        for signature in ('- (BOOL)ks999_binding:', '- (void)ks999_readBack {'):
            check = body(PAGE, signature)
            self.assertLess(check.index('binding.channelIndex >= self.catalog.count'),
                            check.index('self.catalog[binding.channelIndex]'))
            self.assertIn('[entry[@"id"] isEqualToString:binding.channelID]', check)

    def test_catalog_requests_are_lifecycle_or_unconfirmed_channel_row_only(self):
        for stale in ('catalogAttempt', 'scheduleCatalogRetry', 'dispatch_after(', 'ks999_refresh'):
            self.assertNotIn(stale, PAGE)
        request = body(PAGE, '- (void)ks999_requestCatalogIfNeeded {')
        for token in ('self.pageVisible', 'ks999_isCurrentPage', '!ks999_homeChannelCatalogIsConfirmed()',
                      'ks999_requestHomeChannelCatalog()'):
            self.assertIn(token, request)
        appeared = body(PAGE, '- (void)ks999_finishAppearance {')
        self.assertIn('ks999_requestCatalogIfNeeded', appeared)
        self.assertEqual(PAGE.count('ks999_requestHomeChannelCatalog()'), 1)
        tap = body(PAGE, '- (void)ks999_channelRowTapped:')
        for guard in ('gesture.bindingOwner != self', 'gesture.bindingGeneration != self.bindingGeneration',
                      'gesture.view != binding.cell', 'binding.retryGesture != gesture', 'binding.sortBinding',
                      '[self.bindings objectForKey:binding.cell] != binding', 'ks999_homeChannelCatalogIsConfirmed()'):
            self.assertLess(tap.index(guard), tap.index('[self ks999_requestCatalogIfNeeded]'))
        empty = body(PAGE, '- (KS999HomeChannelRetryRow *)ks999_makeEmptyRetryRow')
        for guard in ('retry != page.retryRow', 'retry.window != page.viewIfLoaded.window',
                      'ks999_isCurrentPage', 'ks999_homeChannelCatalogIsConfirmed()'):
            self.assertLess(empty.index(guard), empty.index('[page ks999_requestCatalogIfNeeded]'))
        self.assertNotIn('ks999_setHomeChannel', tap + empty)
        prompt = body(PAGE, '- (void)ks999_updateRetryPrompt {')
        self.assertIn('self.catalog.count && !self.catalogConfirmed', prompt)
        self.assertIn('轻点任一频道行重试', prompt)
        self.assertIn('ks999_updateRetryPrompt', body(PAGE, '- (void)ks999_updateCatalogFromSnapshot {'))
        active = body(PAGE, '- (void)ks999_catalogActive:')
        self.assertIn('ks999_requestCatalogIfNeeded', active)

    def test_transition_keeps_snapshot_and_defers_row_replacement(self):
        update = body(PAGE, '- (void)ks999_updateCatalogFromSnapshot {')
        self.assertLess(update.index('if (!self.pageVisible || ![self ks999_isCurrentPage]) return;'),
                        update.index('self.catalog = latest;'))
        self.assertEqual(PAGE.count('self.catalog = '), 2)
        assert_absent(self, 'catalogNeedsReload', PAGE)
        appeared = body(PAGE, '- (void)viewDidAppear:')
        self.assertIn('ks999_resumeAfterTransition:', appeared)
        resume = body(PAGE, '- (void)ks999_resumeAfterTransition:')
        for token in ('animateAlongsideTransition:nil completion:', 'ks999_finishAppearance',
                      'page.bindingGeneration == generation', 'dispatch_get_main_queue()'):
            self.assertIn(token, resume)
        alert = body(PAGE, '- (void)ks999_showFailure:')
        self.assertIn('ks999_resumeAfterTransition:weakAlert.transitionCoordinator', alert)
        self.assertIn('ks999_updateCatalogFromSnapshot', body(PAGE, '- (void)ks999_finishAppearance {'))

    def test_preference_notification_reads_back_without_list_or_catalog_work(self):
        handler = body(PAGE, '- (void)ks999_preferencesChanged:')
        self.assertIn('ks999_syncVisibleSwitches', handler)
        self.assertIn('dispatch_get_main_queue()', handler)
        for forbidden in ('reloadData', 'reloadSections:', 'ks999_requestHomeChannelCatalog',
                          'ks999_updateCatalogFromSnapshot'):
            self.assertNotIn(forbidden, handler)

    def test_switch_writes_read_back_in_place_for_both_values_and_failures(self):
        changed = body(PAGE, '- (void)ks999_switchChanged:')
        self.assertIn('BOOL saved = ks999_isHomeChannelHidden(identifier) == desired || ks999_setHomeChannelHidden(identifier, desired);', changed)
        channel_write = changed[changed.index('BOOL saved ='):]
        self.assertIn('[self ks999_syncVisibleSwitches]', channel_write)
        self.assertIn('if (!saved)', channel_write)
        self.assertIn('ks999_homeChannelCatalogIsConfirmed()', changed)
        self.assertIn('![latest isEqualToArray:self.catalog]', changed)
        self.assertNotIn('reloadData', changed)
        self.assertNotIn('reloadSections:', changed)
        self.assertNotIn('ks999_requestHomeChannelCatalog', changed)
        sort = body(changed, 'if (binding.sortBinding)')
        self.assertIn('if (ks999_isHomeChannelSortHidden() != desired) ks999_setHomeChannelSortHidden(desired);', sort)
        self.assertIn('ks999_syncVisibleSwitches', sort)
        self.assertIn('return;', sort)
        self.assertNotIn('ks999_homeChannelCatalog', sort)
        self.assertNotIn('reload', sort)

    def test_cached_unconfirmed_rows_are_readable_but_not_writable(self):
        bind = body(PAGE, '- (KS999HomeChannelBinding *)ks999_makeBindingWithTitle:')
        self.assertIn('cell.rightSwitch.enabled = sort || self.catalogConfirmed;', bind)
        self.assertIn('gesture.enabled = !self.catalogConfirmed;', bind)
        self.assertIn('if (!sort)', bind)
        changed = body(PAGE, '- (void)ks999_switchChanged:')
        self.assertLess(changed.index('!ks999_homeChannelCatalogIsConfirmed()'),
                        changed.index('ks999_setHomeChannelHidden(identifier, desired)'))

    def test_cancelled_pop_restores_visible_bindings_without_table_reload(self):
        invalidate = body(PAGE, '- (void)ks999_invalidateBindings {')
        self.assertIn('self.bindingGeneration += 1;', invalidate)
        self.assertIn('self.bindingsInvalidated = YES;', invalidate)
        self.assertIn('[self.bindings removeAllObjects]', invalidate)
        disappeared = body(PAGE, '- (void)viewWillDisappear:')
        self.assertIn('self.pageVisible = NO;', disappeared)
        self.assertIn('ks999_invalidateBindings', disappeared)
        self.assertNotIn('ks999_removeRenderedRows', disappeared + invalidate)
        finish = body(PAGE, '- (void)ks999_finishAppearance {')
        self.assertIn('[self ks999_updateCatalogFromSnapshot]', finish)
        refresh = body(PAGE, '- (void)ks999_updateCatalogFromSnapshot {')
        self.assertIn('if (self.bindingsInvalidated) [self ks999_rebuildRows];', refresh)
        for token in ('reloadData', 'setContentOffset:', '.contentOffset ='):
            assert_absent(self, token, PAGE)


class ExistingPageContracts(unittest.TestCase):
    def test_root_has_navigation_not_old_master_switch(self):
        for stale in ('homeTopBarCell', 'homeTopBarItem', 'homeTopBarHeight',
                      'ks999_addOptionalHomeTopBarSettings', 'ks999_setHomeTopBarSimplifiedEnabled',
                      'ks999_isHomeTopBarSimplifiedEnabled', 'KS999HomeTopBarSimplifiedKey', '精简首页频道'):
            self.assertNotIn(stale, MAIN)
        factory = body(MAIN, 'static BOOL ks999_addOptionalHomeChannelSettings(')
        for token in ('ks999_makeNativeSetting(@"首页频道", @"com.ygxmm.ks999.home-channel-settings", NO)',
                      'item.settingItemType = 2;', 'item.indicatorImage', 'UIAccessibilityTraitButton',
                      '__weak KS999SettingsController *weakPage', '__weak KS999HomeChannelRow *weakRow',
                      'cell.userInteractionEnabled = NO;', 'cell.accessibilityElementsHidden = YES;',
                      '!ks999_publishTimeNativeABI()', '!isfinite(height) || height <= 0',
                      '@catch (__unused NSException *exception)'):
            self.assertIn(token, factory)
        self.assertNotIn('cell.delegate = page', factory)
        self.assertNotIn('rightSwitch', factory)
        self.assertLess(factory.index('!isfinite(height)'), factory.index('page.homeChannelRow = row;'))
        opening = body(MAIN, 'void ks999_openSettings(')
        self.assertEqual(opening.count('ks999_addOptionalHomeChannelSettings(page);'), 1)
        self.assertNotRegex(opening, r'if\s*\([^\n]*ks999_addOptionalHomeChannelSettings')
        self.assertEqual(MAIN.count('ks999_openHomeChannelSettings(self,'), 1)

    def test_root_activation_guards_and_neighboring_settings_rows(self):
        activate = body(MAIN, '- (BOOL)ks999_openHomeChannelPage:(KS999HomeChannelRow *)sender {')
        for guard in ('!NSThread.isMainThread', 'sender != self.homeChannelRow', '!sender.enabled',
                      'sender.window != self.viewIfLoaded.window', 'sender.nativeCell.baseSettingItem != sender.item',
                      'isDescendantOfView:self.scrollView', 'home-channel-settings'):
            self.assertLess(activate.index(guard), activate.index('return ks999_openHomeChannelSettings'))
        opening = body(MAIN, 'void ks999_openSettings(')
        self.assertEqual(opening.count('ks999_makeNativeSettingCell('), 5)
        for token in ('ks999_addOptionalAdFloatSettings(page);',
                      'BOOL hasPublishTimeSettings = ks999_addOptionalPublishTimeSettings(page);',
                      'hotEntryHiddenItem.lastInCard = !hasPublishTimeSettings;',
                      'hotEntryHiddenItem.cardShowsSeparator = hasPublishTimeSettings;'):
            self.assertIn(token, opening)
        changed = body(MAIN, '- (void)settingItemCell:')
        for name in ('SplashAdRemoval', 'BottomBarTransparent', 'FeaturedAdFilter',
                     'CommentInputHidden', 'HotEntryHidden', 'AdFloatHidden'):
            self.assertEqual(changed.count('ks999_set' + name + 'Enabled(sender.isOn);'), 1)
        self.assertNotIn('HomeChannel', changed)
        self.assertIn('KS999PublishTimeRow', MAIN)
        self.assertIn('KS999HomeChannelSettingsController.class', body(MAIN, '- (void)viewWillDisappear:'))

    def test_native_card_geometry_heading_and_navigation_appearance(self):
        loaded = body(PAGE, '- (void)viewDidLoad {')
        for token in ('self.edgesForExtendedLayout = UIRectEdgeAll;',
                      'self.extendedLayoutIncludesOpaqueBars = YES;',
                      'scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;',
                      '[scroll.topAnchor constraintEqualToAnchor:safe.topAnchor]',
                      '[scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor]',
                      '[scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor]',
                      '[scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor]',
                      '[group.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:19]',
                      '[group.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-19]',
                      '[group.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-38]',
                      '[group.topAnchor constraintEqualToAnchor:content.topAnchor constant:12]',
                      '[group.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-12]',
                      'KS999HomeChannelHeading(@"首页频道"), channels',
                      'KS999HomeChannelHeading(@"排序按钮"), sort',
                      '[sectionGap.heightAnchor constraintEqualToConstant:16].active = YES;',
                      'initWithArrangedSubviews:@[channelSection, sectionGap, sortSection]'):
            self.assertIn(token, loaded)
        heading = body(PAGE, 'static UIView *KS999HomeChannelHeading(')
        for token in ('ks999_makeSettingsGroupTitle(text)', 'wrapper.layoutMarginsRelativeArrangement = YES;',
                      'wrapper.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, 16, 8, 16);'):
            self.assertIn(token, heading)
        appearance = body(PAGE, '- (void)ks999_applyPageAppearance')
        for token in ('configureWithOpaqueBackground', 'self.navigationItem.standardAppearance = appearance;',
                      'self.navigationItem.scrollEdgeAppearance = appearance;',
                      'self.navigationItem.compactAppearance = appearance;',
                      'setCompactScrollEdgeAppearance:'):
            self.assertIn(token, appearance)
        for forbidden in ('navigationBar.standardAppearance =', 'navigationBar.scrollEdgeAppearance =',
                          'navigationBar.compactAppearance ='):
            assert_absent(self, forbidden, PAGE)

    def test_native_channel_endpoints_separators_and_independent_sort_card(self):
        bind = body(PAGE, '- (KS999HomeChannelBinding *)ks999_makeBindingWithTitle:')
        # A single channel is both endpoints. Sort is always its own card.
        create = bind.index('ks999_makeNativeSettingCell(item, nil)')
        for token in ('ks999_makeNativeSetting(title, key, YES)', 'item.currentValue = @(on);',
                      'item.firstInCard = sort || index == 0;',
                      'item.lastInCard = sort || index + 1 == self.catalog.count;',
                      'item.cardShowsSeparator = !sort && index + 1 < self.catalog.count;'):
            self.assertIn(token, bind[:create])
        height = bind.index('[cell.heightAnchor constraintEqualToConstant:height].active = YES;')
        for check in ('cell.baseSettingItem != item', '![cell.rightSwitch isKindOfClass:UISwitch.class]',
                      '[cell.class cellHeightWithItem:item]', 'if (!isfinite(height) || height <= 0) return nil;'):
            self.assertIn(check, bind[create:height])
        for token in ('binding.toggle = cell.rightSwitch;', 'binding.item = item;',
                      'binding.channelIndex = index;', 'binding.sortBinding = sort;'):
            self.assertIn(token, bind)
        build = body(PAGE, '- (void)ks999_buildNativeRows {')
        for token in ('channelID:identifier index:index sort:NO', 'channelID:nil index:0 sort:YES',
                      'binding.container = self.channelCard;', 'newSortBinding.container = self.sortCard;'):
            self.assertIn(token, build)

    def test_native_cards_keep_empty_state_and_independent_sort(self):
        self.assertIn('KS999HomeChannelSettingsController : UIViewController', HEADER)
        self.assertIn('self.title = @"首页频道";', PAGE)
        self.assertIn('ks999_homeChannelCatalog()', PAGE)
        for stale in ('UITableViewController', 'UITableViewStyleInsetGrouped', 'UITableViewCell',
                      'dequeueReusableCell', 'accessoryView', '[UISwitch new]', 'UIControlEventValueChanged',
                      '.subviews', 'NSClassFromString(@"UISwitch")', 'MSHook', 'method_setImplementation'):
            assert_absent(self, stale, HEADER + PAGE)
        build = body(PAGE, '- (void)ks999_buildNativeRows {')
        for token in ('[@"隐藏" stringByAppendingString:rawTitle]', '@"隐藏频道排序按钮"',
                      'channelID:nil index:0 sort:YES', 'self.catalog.count == 0', 'ks999_makeEmptyRetryRow',
                      '[self.channelCard addArrangedSubview:binding.cell]',
                      '[self.sortCard addArrangedSubview:newSortBinding.cell]'):
            self.assertIn(token, build)
        empty = body(PAGE, '- (KS999HomeChannelRetryRow *)ks999_makeEmptyRetryRow')
        for token in ('@"暂未读取到首页频道，点此重试"', 'item.settingItemType = 2;', 'UIAccessibilityTraitButton',
                      'ks999_makeNativeSettingCell(item, nil)', 'cell.baseSettingItem != item',
                      '[cell.class cellHeightWithItem:item]', '!isfinite(height) || height <= 0'):
            self.assertIn(token, empty)
        self.assertNotIn('rightSwitch', empty)
        for forbidden in ('NSUserDefaults', 'simplify_home_top_bar', 'setHomeTopBarSimplified',
                          '全选', '全藏', '只留当前', '@"商城"', '@"关注"', 'toggle.tag', 'sender.tag'):
            self.assertNotIn(forbidden, PAGE)

    def test_native_abi_or_partial_row_failure_never_silently_drops_channels(self):
        abi = body(MAIN, 'BOOL ks999_nativeSettingRowABI(void)')
        self.assertIn('ks999_publishTimeNativeABI()', abi)
        self.assertIn('ks999_publishTimeMethodABI(NSClassFromString(@"KSSettingItemCell"), @selector(delegate), NO, \'@\', "")', abi)
        build = body(PAGE, '- (void)ks999_buildNativeRows {')
        self.assertLess(build.index('if (!ks999_nativeSettingRowABI())'),
                        build.index('NSMutableArray<KS999HomeChannelBinding *> *newBindings'))
        self.assertIn('[self ks999_showNativeRowFailure]', build)
        failure = body(PAGE, '- (void)ks999_showNativeRowFailure')
        for token in ('[self ks999_invalidateBindings]', '[self ks999_removeRenderedRows]',
                      'self.nativeRowsAvailable = NO', 'self.catalog.count', 'self.channelFailureLabel',
                      'self.sortFailureLabel', '[self.channelCard addArrangedSubview:self.channelFailureLabel]',
                      '[self.sortCard addArrangedSubview:self.sortFailureLabel]'):
            self.assertIn(token, failure)
        self.assertIn('@catch (__unused NSException *exception) { [self ks999_showNativeRowFailure]; }',
                      body(PAGE, '- (void)ks999_rebuildRows'))
        self.assertIn('newBindings.count != self.catalog.count || !newSortBinding', build)
        self.assertIn('if (!complete || newBindings.count != self.catalog.count || !newSortBinding)', build)
        prompt = body(PAGE, '- (void)ks999_updateRetryPrompt')
        self.assertIn('if (!self.nativeRowsAvailable)', prompt)
        self.assertIn('@"频道暂不可用，请返回后重试"', prompt)

    def test_fresh_native_bindings_retire_old_events(self):
        clear = body(PAGE, '- (void)ks999_removeRenderedRows {')
        for token in ('[self.bindings removeAllObjects]', 'cell.delegate = nil;', 'binding.toggle.enabled = NO;',
                      'removeGestureRecognizer:binding.retryGesture', 'binding.retryGesture.bindingOwner = nil;',
                      'binding.retryGesture.binding = nil;', 'self.retryRow.activate = nil;',
                      'self.sortBinding.cell.delegate = nil;', 'self.sortBinding.toggle.enabled = NO;',
                      '[cell removeFromSuperview]', 'self.channelBindings = @[];'):
            self.assertIn(token, clear)
        build = body(PAGE, '- (void)ks999_buildNativeRows {')
        self.assertLess(build.index('[self ks999_invalidateBindings]'), build.index('[self ks999_removeRenderedRows]'))
        self.assertLess(build.index('[self ks999_removeRenderedRows]'), build.index('self.channelBindings = [newBindings copy]'))
        for token in ('binding.generation = self.bindingGeneration;', 'newSortBinding.generation = self.bindingGeneration;',
                      '[self.bindings setObject:binding forKey:binding.cell]', 'binding.cell.delegate = self;',
                      '[self.bindings setObject:newSortBinding forKey:newSortBinding.cell]',
                      'newSortBinding.cell.delegate = self;', 'self.bindingsInvalidated = NO;'):
            self.assertIn(token, build)
        self.assertIn('NSPointerFunctionsObjectPointerPersonality', body(PAGE, '- (void)viewDidLoad {'))

    def test_switch_writes_do_not_depend_on_data_source_identity(self):
        changed = body(PAGE, '- (void)ks999_switchChanged:')
        # UIKit can wrap the data source while the controller remains the delegate.
        assert_absent(self, 'dataSource', changed)
        self.assertEqual(changed.count('ks999_setHomeChannelHidden('), 1)
        self.assertEqual(changed.count('ks999_setHomeChannelSortHidden('), 1)

    def test_native_delegate_binding_window_page_navigation_and_catalog_guards(self):
        signature = '- (void)settingItemCell:(KSSettingItemCell *)cell didChangeSwitcher:(UISwitch *)sender'
        self.assertIn(signature, MAIN)
        delegate = body(PAGE, signature)
        for guard in ('!NSThread.isMainThread', 'self.busy', 'self.refreshing', 'self.bindingsInvalidated',
                      '!self.pageVisible', '![self ks999_isCurrentPage]', 'NSClassFromString(@"KSSettingItemCell")',
                      '![sender isKindOfClass:UISwitch.class]', 'self.busy = YES;'):
            self.assertLess(delegate.index(guard), delegate.index('[self ks999_switchChanged:cell sender:sender]'))
        self.assertIn('@finally { self.busy = NO; }', delegate)
        changed = body(PAGE, '- (void)ks999_switchChanged:')
        check = body(PAGE, '- (BOOL)ks999_binding:')
        for guard in ('binding.toggle != sender', 'binding.owner != self', 'binding.generation != self.bindingGeneration',
                      'binding.cell != cell', 'binding.cell.delegate != self', 'binding.cell.baseSettingItem != binding.item',
                      'binding.cell.rightSwitch != sender', '!sender.enabled', 'cell.window != self.viewIfLoaded.window',
                      'sender.window != cell.window', 'cell.superview != binding.container',
                      '![cell isDescendantOfView:self.scrollView]', '![binding.container isDescendantOfView:self.scrollView]'):
            self.assertLess(check.index(guard), check.index('if (binding.sortBinding)'))
        for token in ('binding == self.sortBinding', 'binding.container == self.sortCard', '!binding.channelID',
                      'binding.channelIndex >= self.channelBindings.count', 'self.channelBindings[binding.channelIndex] != binding',
                      'binding.container != self.channelCard', '[entry[@"id"] isEqualToString:binding.channelID]',
                      '[binding.item.settingKey isEqualToString:expectedKey]'):
            self.assertIn(token, check)
        for guard in ('[self.bindings objectForKey:cell]', '![self ks999_binding:binding matchesCell:cell sender:sender]'):
            self.assertLess(changed.index(guard), changed.index('ks999_setHomeChannelSortHidden(desired)'))
        for guard in ('!self.catalogConfirmed', '![latest isEqualToArray:self.catalog]', '!ks999_homeChannelCatalogIsConfirmed()'):
            self.assertLess(changed.index(guard), changed.index('ks999_setHomeChannelHidden(identifier, desired)'))
        current = body(PAGE, '- (BOOL)ks999_isCurrentPage')
        self.assertIn('applicationState == UIApplicationStateActive', current)
        self.assertIn('self.viewIfLoaded.window == navigation.viewIfLoaded.window', current)
        for token in ('navigation.topViewController == self', 'self.navigationController == navigation',
                      '!navigation.transitionCoordinator', '!self.transitionCoordinator',
                      '!navigation.presentedViewController', '!self.presentedViewController',
                      '!self.isBeingDismissed', '!self.isMovingFromParentViewController'):
            self.assertIn(token, current)

    def test_error_readback_preference_observer_and_navigation_safety(self):
        changed = body(PAGE, '- (void)ks999_switchChanged:')
        self.assertIn('BOOL saved = ks999_isHomeChannelHidden(identifier) == desired || ks999_setHomeChannelHidden(identifier, desired);', changed)
        self.assertIn('[self ks999_syncVisibleSwitches]', changed)
        self.assertIn('if (!saved)', changed)
        self.assertIn('至少保留一个频道', changed)
        self.assertIn('频道目录已变化', changed)
        notify = body(PAGE, '- (void)ks999_preferencesChanged:')
        self.assertIn('dispatch_get_main_queue()', notify)
        self.assertIn('ks999_syncVisibleSwitches', notify)
        self.assertNotIn('reloadData', notify)
        opened = body(PAGE, 'BOOL ks999_openHomeChannelSettings(')
        for guard in ('!NSThread.isMainThread', 'navigation.topViewController != owner',
                      'owner.viewIfLoaded.window != navigation.viewIfLoaded.window',
                      'navigation.transitionCoordinator', 'owner.transitionCoordinator',
                      'navigation.presentedViewController', 'owner.presentedViewController'):
            self.assertLess(opened.index(guard), opened.index('[navigation pushViewController:page animated:YES]'))
        appearance = body(PAGE, '- (void)ks999_applyPageAppearance')
        self.assertIn('configureWithOpaqueBackground', appearance)
        for slot in ('standardAppearance', 'scrollEdgeAppearance', 'compactAppearance'):
            self.assertIn('self.navigationItem.' + slot, appearance)
            self.assertNotIn('navigationBar.' + slot + ' =', PAGE)
        self.assertNotIn('[UIWindow new]', MAIN + PAGE)
        self.assertNotIn('presentViewController:page', PAGE)

class FakePreferences:
    def __init__(self, catalog=('701', '805', '912'), confirmed=True):
        self.catalog = tuple(catalog)
        self.confirmed = bool(confirmed and catalog)
        self.hidden = set()
        self.sort = False
        self.writes = []
        self.reject_next = False

    def set_channel(self, identifier, hidden):
        if not self.confirmed or identifier not in self.catalog:
            return False
        candidate = self.hidden | {identifier} if hidden else self.hidden - {identifier}
        if not set(self.catalog) - candidate:
            return False
        if self.reject_next:
            self.reject_next = False
            return False
        self.hidden = candidate
        self.writes.append(('channel', identifier, hidden))
        return True

    def set_sort(self, hidden):
        self.sort = bool(hidden)
        self.writes.append(('sort', self.sort))


class FakeCell:
    def __init__(self):
        self.toggle = None
        self.identifier = None
        self.sort = False
        self.row_identifier = None
        self.row_sort = False
        self.generation = 0
        self.current = True

    def clear(self):
        if self.toggle:
            self.toggle.enabled = False
            self.toggle.owner = None
            self.toggle.cell = None
        self.toggle = None
        self.identifier = None
        self.sort = False
        self.generation = 0


class FakeSwitch:
    def __init__(self, owner, cell, identifier, sort):
        self.owner, self.cell = owner, cell
        self.identifier, self.sort = identifier, sort
        self.generation = owner.generation
        self.enabled = sort or owner.prefs.confirmed
        self.on = owner.prefs.sort if sort else identifier in owner.prefs.hidden


class FakePage:
    """Independent event model; these fakes do not invoke Objective-C code."""
    def __init__(self, prefs):
        self.prefs = prefs
        self.catalog = tuple(prefs.catalog)
        self.confirmed = bool(prefs.confirmed and prefs.catalog)
        self.generation = 1
        self.cells = []
        self.main = self.current = self.window = self.table = self.navigation = True
        self.delegate = self.data_source = self
        self.table_window = self.window
        self.visible = False
        self.invalidated = False
        self.section_reloads = self.full_reloads = self.requests = 0
        self.message = None
        self.scroll = 0.0

    def bind(self, cell, identifier=None, sort=False):
        cell.clear()
        toggle = FakeSwitch(self, cell, identifier, sort)
        toggle.window = cell.window = self.table_window
        cell.toggle, cell.identifier = toggle, identifier
        cell.sort, cell.generation = sort, self.generation
        cell.row_identifier, cell.row_sort = identifier, sort
        if cell not in self.cells:
            self.cells.append(cell)
        return toggle

    def sync(self):
        for cell in self.cells:
            toggle = cell.toggle
            if not (toggle and toggle.owner is self and toggle.cell is cell and
                    toggle.generation == self.generation == cell.generation and cell.current):
                continue
            if toggle.sort:
                toggle.on, toggle.enabled = self.prefs.sort, True
            elif self.catalog == self.prefs.catalog and cell.identifier == toggle.identifier:
                toggle.on = toggle.identifier in self.prefs.hidden
                toggle.enabled = self.confirmed

    def snapshot(self):
        if not self.visible or not self.current:
            return
        if self.prefs.catalog:
            self.confirmed = self.prefs.confirmed
            if self.catalog != self.prefs.catalog:
                self.catalog = tuple(self.prefs.catalog)
                self.section_reloads += 1
        self.sync()

    def catalog_changed(self):
        self.snapshot()

    def preference_changed(self):
        self.sync()

    def request_if_needed(self):
        if self.visible and self.current and not self.prefs.confirmed:
            self.requests += 1

    def view_will_appear(self):
        self.snapshot()

    def view_did_appear(self):
        self.visible = True
        self.snapshot()
        if self.invalidated:
            for cell in self.cells:
                if cell.current:
                    self.bind(cell, cell.row_identifier, cell.row_sort)
            self.invalidated = False
        self.request_if_needed()

    def tap_channel(self, row=0):
        if 0 <= row < max(len(self.catalog), 1):
            self.request_if_needed()

    def foreground(self):
        if self.visible and self.current:
            self.snapshot()
            self.request_if_needed()

    def will_disappear(self):
        self.visible = False
        self.generation += 1
        self.invalidated = True
        for cell in self.cells:
            cell.clear()

    def event(self, sender, desired):
        if not all((self.main, self.current, self.window, self.table, self.navigation)):
            return False
        cell = sender.cell
        if not (self.delegate is self and sender.enabled and sender.owner is self and cell and cell.current and
                sender.window is cell.window is self.table_window is self.window and
                sender.generation == self.generation == cell.generation and cell.toggle is sender and
                cell.row_identifier == cell.identifier == sender.identifier and
                cell.row_sort == cell.sort == sender.sort):
            return False
        if sender.sort:
            if sender.identifier is not None:
                return False
            self.prefs.set_sort(desired)
            self.sync()
            return True
        identifier = sender.identifier
        if (identifier not in self.catalog or self.catalog != self.prefs.catalog or
                not self.prefs.confirmed):
            sender.on = identifier in self.prefs.hidden
            self.snapshot()
            self.message = 'catalog changed or unconfirmed'
            return False
        saved = self.prefs.set_channel(identifier, desired)
        self.sync()
        if not saved:
            self.message = 'refused; latest preference read back'
        return saved


class ExplicitBehaviorModelTests(unittest.TestCase):
    def test_wrapped_data_source_saves_each_channel_and_sort_change_once(self):
        prefs = FakePreferences(('4', '805'))
        page = FakePage(prefs)
        page.data_source = proxy(page)
        self.assertIsNot(page.data_source, page)
        self.assertIs(page.delegate, page)
        page.view_did_appear()
        channel = page.bind(FakeCell(), '4')
        sort = page.bind(FakeCell(), sort=True)
        expected = []
        for desired in (True, False):
            self.assertTrue(page.event(channel, desired))
            expected.append(('channel', '4', desired))
            self.assertEqual(prefs.writes, expected)
            self.assertEqual(channel.on, desired)
            self.assertEqual(prefs.hidden, {'4'} if desired else set())
            self.assertTrue(page.event(sort, desired))
            expected.append(('sort', desired))
            self.assertEqual(prefs.writes, expected)
            self.assertEqual(sort.on, desired)
            self.assertEqual(prefs.sort, desired)

    def test_wrapped_data_source_still_rejects_invalid_bindings(self):
        for sort in (False, True):
            prefs = FakePreferences(('4', '805'))
            page, cell = FakePage(prefs), FakeCell()
            page.data_source = proxy(page)
            page.view_did_appear()
            sender = page.bind(cell, None if sort else '4', sort)
            for target, field, invalid in ((page, 'delegate', object()), (cell, 'current', False),
                                           (sender, 'generation', 0), (cell, 'generation', 0),
                                           (sender, 'window', object()), (cell, 'window', object()),
                                           (page, 'table_window', object()), (sender, 'owner', object()),
                                           (cell, 'identifier', '805'), (cell, 'row_identifier', '805')):
                with self.subTest(sort=sort, target=type(target).__name__, field=field):
                    original = getattr(target, field)
                    setattr(target, field, invalid)
                    self.assertFalse(page.event(sender, True))
                    self.assertEqual(prefs.writes, [])
                    setattr(target, field, original)

    def test_cached_confirmed_page_uses_snapshot_and_never_refetches_on_return_or_write(self):
        prefs = FakePreferences()
        page, cell = FakePage(prefs), FakeCell()
        original = page.bind(cell, '701')
        page.view_will_appear()
        page.view_did_appear()
        self.assertEqual(page.catalog, prefs.catalog)
        self.assertEqual(page.requests, 0)
        page.will_disappear()
        page.view_will_appear()
        page.view_did_appear()
        self.assertEqual(page.requests, 0)
        channel = cell.toggle
        self.assertTrue(page.event(channel, True))
        self.assertEqual(page.requests, 0)
        self.assertEqual(page.full_reloads, 0)
        self.assertEqual(page.section_reloads, 0)
        self.assertIsNot(cell.toggle, original)

    def test_empty_and_cached_unconfirmed_request_only_after_display_and_disable_channels(self):
        prefs = FakePreferences(('701', '805'), confirmed=False)
        page, channel, sort = FakePage(prefs), FakeCell(), FakeCell()
        self.assertFalse(page.bind(channel, '701').enabled)
        self.assertTrue(page.bind(sort, sort=True).enabled)
        page.view_will_appear()
        self.assertEqual(page.requests, 0)
        page.view_did_appear()
        self.assertEqual(page.requests, 1)
        prefs.catalog = ()
        prefs.confirmed = False
        empty = FakePage(prefs)
        empty.view_will_appear()
        self.assertEqual(empty.requests, 0)
        empty.view_did_appear()
        self.assertEqual(empty.requests, 1)
        empty.tap_channel()
        self.assertEqual(empty.requests, 2)

    def test_equal_catalog_confirmation_enables_switches_without_replacing_rows(self):
        prefs = FakePreferences(('701', '805'), confirmed=False)
        page, cell = FakePage(prefs), FakeCell()
        switch = page.bind(cell, '701')
        page.view_did_appear()
        prefs.confirmed = True
        prefs.hidden.add('701')
        page.catalog_changed()
        self.assertEqual(page.section_reloads, 0)
        self.assertIs(cell.toggle, switch)
        self.assertTrue(switch.enabled)
        self.assertTrue(switch.on)

    def test_changed_nonempty_catalog_reloads_only_channel_section_empty_never_erases(self):
        prefs = FakePreferences(('701', '805'))
        page, cell = FakePage(prefs), FakeCell()
        page.bind(cell, '701')
        page.view_did_appear()
        prefs.catalog = ('805', '912')
        page.catalog_changed()
        self.assertEqual(page.catalog, ('805', '912'))
        self.assertEqual(page.section_reloads, 1)
        self.assertEqual(page.full_reloads, 0)
        prefs.catalog = ()
        page.catalog_changed()
        self.assertEqual(page.catalog, ('805', '912'))
        self.assertEqual(page.section_reloads, 1)

    def test_preference_notifications_and_failed_write_read_back_latest_in_place(self):
        prefs = FakePreferences(('701', '805'))
        page, cell = FakePage(prefs), FakeCell()
        switch = page.bind(cell, '701')
        page.scroll = 123.5
        prefs.hidden.add('701')
        page.preference_changed()
        self.assertTrue(switch.on)
        self.assertIs(cell.toggle, switch)
        self.assertEqual(page.scroll, 123.5)
        self.assertEqual(page.full_reloads + page.section_reloads, 0)
        prefs.reject_next = True
        self.assertFalse(page.event(switch, False))
        self.assertTrue(switch.on)
        self.assertIs(cell.toggle, switch)
        self.assertEqual(page.scroll, 123.5)
        self.assertEqual(page.full_reloads + page.section_reloads, 0)

    def test_successful_close_reads_back_false_without_rebinding_or_fetch(self):
        prefs = FakePreferences(('701', '805'))
        page, cell = FakePage(prefs), FakeCell()
        page.visible = True
        prefs.hidden.add('701')
        switch = page.bind(cell, '701')
        self.assertTrue(switch.on)
        self.assertTrue(page.event(switch, False))
        self.assertFalse(switch.on)
        self.assertEqual(prefs.hidden, set())
        self.assertIs(cell.toggle, switch)
        self.assertEqual(page.requests, 0)
        self.assertEqual(page.full_reloads + page.section_reloads, 0)

    def test_last_visible_refusal_reads_back_on_and_preserves_other_channel(self):
        prefs = FakePreferences(('701', '805'))
        prefs.hidden.add('805')
        page, cell = FakePage(prefs), FakeCell()
        switch = page.bind(cell, '701')
        self.assertFalse(page.event(switch, True))
        self.assertFalse(switch.on)
        self.assertEqual(prefs.hidden, {'805'})
        self.assertIn('refused', page.message)

    def test_cached_snapshot_mismatch_or_unconfirmed_event_never_writes(self):
        for replacement, confirmed in ((('805', '701'), True), (('805',), True), (('701', '805'), False)):
            prefs = FakePreferences(('701', '805'))
            page, cell = FakePage(prefs), FakeCell()
            page.data_source = proxy(page)
            switch = page.bind(cell, '701')
            prefs.catalog, prefs.confirmed = replacement, confirmed
            self.assertFalse(page.event(switch, True))
            self.assertEqual(prefs.writes, [])
            self.assertIn('catalog', page.message)

    def test_reused_cell_old_switch_cannot_write_new_channel(self):
        prefs = FakePreferences()
        page, cell = FakePage(prefs), FakeCell()
        old = page.bind(cell, '701')
        fresh = page.bind(cell, '805')
        self.assertFalse(page.event(old, True))
        self.assertEqual(prefs.writes, [])
        self.assertTrue(page.event(fresh, True))
        self.assertEqual(prefs.hidden, {'805'})

    def test_cancelled_pop_restores_same_visible_cell_and_scroll_with_fresh_binding(self):
        prefs = FakePreferences()
        page, cell = FakePage(prefs), FakeCell()
        old = page.bind(cell, '701')
        page.scroll = 342.0
        page.will_disappear()
        self.assertFalse(page.event(old, True))
        page.view_did_appear()
        self.assertIsNotNone(cell.toggle)
        self.assertIsNot(cell.toggle, old)
        self.assertEqual(page.scroll, 342.0)
        self.assertFalse(page.invalidated)
        self.assertEqual(page.full_reloads, 0)

    def test_directory_update_during_transition_is_applied_on_return(self):
        prefs = FakePreferences()
        page = FakePage(prefs)
        page.will_disappear()
        prefs.catalog = ('805', '912')
        page.catalog_changed()
        self.assertEqual(page.catalog[2], '912')
        self.assertEqual(page.section_reloads, 0)
        page.view_did_appear()
        self.assertEqual(page.catalog, ('805', '912'))
        self.assertEqual(page.section_reloads, 1)
        self.assertEqual(page.full_reloads, 0)

    def test_alert_holds_table_then_applies_latest_snapshot_once(self):
        prefs = FakePreferences()
        page = FakePage(prefs)
        page.view_did_appear()
        page.current = False
        for prefs.catalog in (('701', '805'), ('912',)):
            page.catalog_changed()
            self.assertEqual(page.catalog, ('701', '805', '912'))
            self.assertEqual(page.section_reloads, 0)
        page.current = True
        page.snapshot()
        self.assertEqual(page.catalog, ('912',))
        self.assertEqual((page.section_reloads, page.requests), (1, 0))

    def test_confirmation_revoked_can_retry_second_cached_row_without_writing(self):
        prefs = FakePreferences()
        page = FakePage(prefs)
        page.view_did_appear()
        switch = page.bind(FakeCell(), '805')
        page.tap_channel(1)
        self.assertEqual(page.requests, 0)
        prefs.confirmed = False
        page.catalog_changed()
        self.assertFalse(switch.enabled)
        self.assertFalse(page.event(switch, True))
        page.tap_channel(1)
        self.assertEqual(page.requests, 1)
        prefs.confirmed = True
        page.catalog_changed()
        self.assertTrue(switch.enabled)
        self.assertEqual(page.section_reloads, 0)
        self.assertEqual(prefs.writes, [])

    def test_main_window_table_page_navigation_gates_all_old_events(self):
        for gates in product((False, True), repeat=5):
            prefs = FakePreferences()
            page, cell = FakePage(prefs), FakeCell()
            sender = page.bind(cell, '701')
            page.main, page.current, page.window, page.table, page.navigation = gates
            self.assertEqual(page.event(sender, True), all(gates))
            self.assertEqual(len(prefs.writes), int(all(gates)))

    def test_sort_and_channel_preferences_remain_independent(self):
        prefs = FakePreferences()
        prefs.sort = True
        page, cell = FakePage(prefs), FakeCell()
        self.assertTrue(page.event(page.bind(cell, '701'), True))
        self.assertTrue(prefs.sort)
        self.assertEqual(prefs.writes[-1], ('channel', '701', True))
        sort_cell = FakeCell()
        self.assertTrue(page.event(page.bind(sort_cell, sort=True), False))
        self.assertEqual(prefs.hidden, {'701'})
        self.assertFalse(prefs.sort)


if __name__ == '__main__':
    unittest.main()
