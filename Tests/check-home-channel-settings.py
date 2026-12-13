#!/usr/bin/env python3
"""Source contracts + explicit pure fakes, NOT Objective-C/UIKit/runtime execution."""
from pathlib import Path
from itertools import product
import re
import unittest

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


class CatalogRetryTests(unittest.TestCase):
    def test_empty_page_retries_provider(self):
        refresh = body(PAGE, '- (void)ks999_refresh {')
        self.assertIn('if (!self.catalog.count) [self ks999_scheduleCatalogRetry]', refresh)
        retry = body(PAGE, '- (void)ks999_scheduleCatalogRetry {')
        for token in ('dispatch_after(', 'dispatch_get_main_queue()', 'page.catalog.count', 'ks999_isCurrentPage', '[page ks999_refresh]', 'self.catalogAttempt >=', 'self.catalogAttempt += 1'):
            self.assertIn(token, retry)

    def test_cancel_and_reopen(self):
        self.assertIn('self.catalogVisible = YES', body(PAGE, '- (void)viewDidAppear:'))
        self.assertIn('self.catalogVisible = NO', body(PAGE, '- (void)viewWillDisappear:'))
        self.assertIn('generation != page.bindingGeneration', body(PAGE, '- (void)ks999_scheduleCatalogRetry {'))

    def test_tap_and_foreground(self):
        self.assertIn('UIApplicationDidBecomeActiveNotification', PAGE)
        for sig in ('- (void)ks999_catalogActive:', 'didSelectRowAtIndexPath:'):
            self.assertIn('ks999_retryEmptyCatalog', body(PAGE, sig))
        self.assertIn('self.catalogAttempt = 0', body(PAGE, '- (void)ks999_retryEmptyCatalog {'))

    def test_v35_empty_then_five_model(self):
        channels = ('12','2','3','4','55')
        def replay(results, limit=5):
            rows, calls = (), 0
            for result in results:
                if rows or calls >= limit: break
                rows, calls = result, calls + 1
            return rows, calls
        self.assertEqual(replay([(),channels,()]), (channels,2))
        self.assertEqual(replay([()]*8), ((),5))


class SourceContracts(unittest.TestCase):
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

    def test_root_activation_and_existing_rows(self):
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

    def test_standard_dynamic_table_empty_and_independent_sort(self):
        self.assertIn(': UITableViewController', HEADER)
        self.assertIn('initWithStyle:UITableViewStyleInsetGrouped', PAGE)
        self.assertIn('self.title = @"自定义隐藏";', PAGE)
        self.assertIn('self.catalog = ks999_homeChannelCatalog() ?: @[];', PAGE)
        cell = body(PAGE, '- (UITableViewCell *)tableView:')
        for token in ('entry[@"id"]', 'entry[@"title"]', '@"隐藏频道排序按钮"',
                      '@"暂未读取到首页频道，点此重试"', 'return cell;',
                      'ks999_isHomeChannelSortHidden()', 'ks999_isHomeChannelHidden(identifier)'):
            self.assertIn(token, cell)
        empty = body(cell, 'if (indexPath.section == 0 && self.catalog.count == 0)')
        self.assertNotIn('new]', empty)
        self.assertIn('section == 0 ? MAX((NSInteger)self.catalog.count, 1) : 1', PAGE)
        for forbidden in ('NSUserDefaults', 'simplify_home_top_bar', 'setHomeTopBarSimplified',
                          '全选', '全藏', '只留当前', '@"商城"', '@"关注"', 'toggle.tag', 'sender.tag'):
            self.assertNotIn(forbidden, PAGE)

    def test_fresh_switch_each_rebind_invalidates_detached_old_events(self):
        clear = body(PAGE, '- (void)ks999_clearBinding {')
        for token in ('removeTarget:nil', 'old.bindingOwner = nil;', 'old.bindingCell = nil;',
                      'old.enabled = NO;', 'self.accessoryView = nil;', 'self.channelID = nil;'):
            self.assertIn(token, clear)
        self.assertIn('[self ks999_clearBinding]', body(PAGE, '- (void)prepareForReuse'))
        cell = body(PAGE, '- (UITableViewCell *)tableView:')
        self.assertIn('KS999HomeChannelSwitch *toggle = [KS999HomeChannelSwitch new];', cell)
        self.assertLess(cell.index('[cell ks999_clearBinding]'), cell.index('[KS999HomeChannelSwitch new]'))
        self.assertIn('self.bindingGeneration += 1;', body(PAGE, '- (void)ks999_invalidateBindings'))
        refresh = body(PAGE, '- (void)ks999_refresh {')
        self.assertLess(refresh.index('ks999_invalidateBindings'), refresh.index('reloadData'))
        self.assertIn('ks999_invalidateBindings', body(PAGE, '- (void)viewWillDisappear:'))

    def test_strict_sender_table_window_page_navigation_and_catalog_guards(self):
        changed = body(PAGE, '- (void)ks999_switchChanged:(KS999HomeChannelSwitch *)sender {')
        for guard in ('!NSThread.isMainThread', '![self ks999_isCurrentPage]', '!sender.enabled',
                      'sender.bindingOwner != self', 'sender.bindingGeneration != self.bindingGeneration',
                      'cell.accessoryView != sender', 'cell.bindingGeneration != self.bindingGeneration',
                      'cell.sortBinding != sender.sortBinding', 'cell.window != self.viewIfLoaded.window',
                      'sender.window != cell.window', 'table.window != cell.window', 'table.delegate != self',
                      'table.dataSource != self', '![sender isDescendantOfView:cell]',
                      '![cell isDescendantOfView:table]', '[table cellForRowAtIndexPath:path] != cell'):
            self.assertLess(changed.index(guard), changed.index('ks999_setHomeChannelSortHidden(desired)'))
        for guard in ('[cell.channelID isEqualToString:identifier]',
                      'self.catalog[(NSUInteger)path.row][@"id"]', '![latest isEqualToArray:self.catalog]'):
            self.assertLess(changed.index(guard), changed.index('ks999_setHomeChannelHidden(identifier, desired)'))
        current = body(PAGE, '- (BOOL)ks999_isCurrentPage')
        for token in ('navigation.topViewController == self', 'self.navigationController == navigation',
                      '!navigation.transitionCoordinator', '!self.transitionCoordinator',
                      '!navigation.presentedViewController', '!self.presentedViewController',
                      '!self.isBeingDismissed', '!self.isMovingFromParentViewController'):
            self.assertIn(token, current)

    def test_failure_readback_refresh_notifications_and_navigation(self):
        changed = body(PAGE, '- (void)ks999_switchChanged:(KS999HomeChannelSwitch *)sender {')
        self.assertIn('BOOL saved = ks999_setHomeChannelHidden(identifier, desired);', changed)
        self.assertIn('setOn:ks999_isHomeChannelHidden(identifier)', changed)
        self.assertIn('if (!saved)', changed)
        self.assertIn('至少保留一个频道', changed)
        self.assertIn('频道目录已变化', changed)
        self.assertIn('[self ks999_refresh]', body(PAGE, '- (void)viewWillAppear:'))
        notify = body(PAGE, '- (void)ks999_preferencesChanged:')
        self.assertIn('dispatch_get_main_queue()', notify)
        self.assertIn('ks999_refresh', notify)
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

# Explicit independent fakes below. They never import or execute production code.
class FakePreferences:
    def __init__(self, catalog=('701', '805', '912')):
        self.catalog = tuple(catalog)
        self.hidden = set()
        self.sort = False
        self.writes = []

    def set_channel(self, identifier, hidden):
        if identifier not in self.catalog:
            return False
        candidate = self.hidden | {identifier} if hidden else self.hidden - {identifier}
        if not set(self.catalog) - candidate:
            return False
        self.hidden = candidate
        self.writes.append(('channel', identifier, hidden))
        return True


class FakeCell:
    def __init__(self):
        self.toggle = None
        self.identifier = None
        self.generation = 0
        self.sort = False
        self.current = True

    def clear(self):
        if self.toggle:
            self.toggle.enabled = False
            self.toggle.owner = None
            self.toggle.cell = None
        self.toggle = None
        self.identifier = None
        self.generation = 0


class FakeSwitch:
    def __init__(self, owner, cell, identifier, sort):
        self.owner, self.cell, self.identifier, self.sort = owner, cell, identifier, sort
        self.generation = owner.generation
        self.enabled = True
        self.on = owner.prefs.sort if sort else identifier in owner.prefs.hidden


class FakePage:
    def __init__(self, prefs):
        self.prefs = prefs
        self.catalog = tuple(prefs.catalog)
        self.generation = 1
        self.main = self.current = self.window = self.table = self.navigation = True
        self.cells = []
        self.message = None

    def bind(self, cell, identifier=None, sort=False):
        cell.clear()
        toggle = FakeSwitch(self, cell, identifier, sort)
        cell.toggle, cell.identifier = toggle, identifier
        cell.sort, cell.generation = sort, self.generation
        if cell not in self.cells:
            self.cells.append(cell)
        return toggle

    def reload(self):
        self.generation += 1
        for cell in self.cells:
            cell.clear()
        self.catalog = tuple(self.prefs.catalog)

    def event(self, sender, desired):
        if not all((self.main, self.current, self.window, self.table, self.navigation)):
            return False
        cell = sender.cell
        if not (sender.enabled and sender.owner is self and cell and cell.current and
                sender.generation == self.generation == cell.generation and
                cell.toggle is sender and cell.identifier == sender.identifier and
                cell.sort == sender.sort):
            return False
        if sender.sort:
            if sender.identifier is not None:
                return False
            self.prefs.sort = desired
            self.prefs.writes.append(('sort', desired))
            self.reload()
            return True
        identifier = sender.identifier
        if identifier not in self.catalog:
            return False
        if self.catalog != self.prefs.catalog:
            sender.on = identifier in self.prefs.hidden
            self.message = 'catalog changed'
            self.reload()
            return False
        saved = self.prefs.set_channel(identifier, desired)
        sender.on = identifier in self.prefs.hidden
        self.reload()
        if not saved:
            self.message = 'keep at least one or catalog changed'
        return saved


class ExplicitFakeModelTests(unittest.TestCase):
    def test_reused_cell_queued_old_switch_never_writes_new_identifier(self):
        prefs = FakePreferences()
        page, cell = FakePage(prefs), FakeCell()
        old = page.bind(cell, '701')
        fresh = page.bind(cell, '805')
        self.assertIsNot(old, fresh)
        self.assertFalse(page.event(old, True))
        self.assertEqual(prefs.writes, [])
        self.assertTrue(page.event(fresh, True))
        self.assertEqual(prefs.hidden, {'805'})
        self.assertEqual(prefs.writes, [('channel', '805', True)])

    def test_last_visible_refusal_readback_and_recovery(self):
        prefs = FakePreferences(('701', '805'))
        page, cell = FakePage(prefs), FakeCell()
        self.assertTrue(page.event(page.bind(cell, '701'), True))
        last = page.bind(cell, '805')
        self.assertFalse(page.event(last, True))
        self.assertFalse(last.on)
        self.assertIn('at least one', page.message)
        self.assertEqual(prefs.hidden, {'701'})
        self.assertEqual(len(prefs.writes), 1)
        self.assertTrue(page.event(page.bind(cell, '701'), False))
        self.assertTrue(page.event(page.bind(cell, '805'), True))
        self.assertEqual(prefs.hidden, {'805'})

    def test_reload_disappear_and_wrong_owner_reject_all_old_events(self):
        prefs = FakePreferences()
        page, cell = FakePage(prefs), FakeCell()
        old = page.bind(cell, '701')
        page.reload()
        page.bind(cell, '912')
        self.assertFalse(page.event(old, True))
        foreign = FakePage(prefs).bind(FakeCell(), '701')
        self.assertFalse(page.event(foreign, True))
        self.assertEqual(prefs.writes, [])

    def test_cell_switch_identity_id_generation_and_visibility_each_required(self):
        mutations = (
            lambda page, cell, sender: setattr(cell, 'toggle', object()),
            lambda page, cell, sender: setattr(cell, 'identifier', '805'),
            lambda page, cell, sender: setattr(sender, 'identifier', '912'),
            lambda page, cell, sender: setattr(cell, 'generation', 0),
            lambda page, cell, sender: setattr(sender, 'generation', 0),
            lambda page, cell, sender: setattr(cell, 'current', False),
            lambda page, cell, sender: setattr(cell, 'sort', True),
            lambda page, cell, sender: setattr(sender, 'enabled', False),
        )
        for mutate in mutations:
            prefs = FakePreferences()
            page, cell = FakePage(prefs), FakeCell()
            sender = page.bind(cell, '701')
            mutate(page, cell, sender)
            self.assertFalse(page.event(sender, True))
            self.assertEqual(prefs.writes, [])

    def test_main_window_table_page_navigation_each_required(self):
        for gates in product((False, True), repeat=5):
            prefs = FakePreferences()
            page = FakePage(prefs)
            sender = page.bind(FakeCell(), '701')
            page.main, page.current, page.window, page.table, page.navigation = gates
            self.assertEqual(page.event(sender, True), all(gates))
            self.assertEqual(len(prefs.writes), int(all(gates)))

    def test_directory_reorder_removal_or_empty_prevents_stale_write(self):
        for changed in (('805', '701', '912'), ('805', '912'), ()):
            prefs = FakePreferences()
            page = FakePage(prefs)
            sender = page.bind(FakeCell(), '701')
            prefs.catalog = changed
            self.assertFalse(page.event(sender, True))
            self.assertEqual(prefs.writes, [])
            self.assertEqual(page.catalog, changed)
            self.assertEqual(page.message, 'catalog changed')

    def test_empty_catalog_has_no_fake_channels_sort_stays_independent(self):
        prefs = FakePreferences(())
        page, cell = FakePage(prefs), FakeCell()
        self.assertEqual(page.catalog, ())
        self.assertTrue(page.event(page.bind(cell, sort=True), True))
        self.assertTrue(prefs.sort)
        self.assertEqual(prefs.hidden, set())
        self.assertEqual(prefs.writes, [('sort', True)])

    def test_fast_notifications_always_refresh_latest_and_do_not_write(self):
        prefs = FakePreferences()
        page = FakePage(prefs)
        prefs.hidden = {'701'}
        notifications = [page.reload]
        prefs.hidden = {'805'}
        notifications.append(page.reload)
        for notify in notifications:
            notify()
            sender = page.bind(FakeCell(), '805')
            self.assertTrue(sender.on)
        self.assertEqual(prefs.writes, [])

    def test_channel_actions_do_not_change_sort(self):
        prefs = FakePreferences()
        prefs.sort = True
        page = FakePage(prefs)
        self.assertTrue(page.event(page.bind(FakeCell(), '701'), True))
        self.assertTrue(prefs.sort)
        self.assertEqual(prefs.writes, [('channel', '701', True)])


if __name__ == '__main__':
    unittest.main(verbosity=2)
