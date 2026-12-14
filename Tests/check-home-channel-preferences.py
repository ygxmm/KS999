#!/usr/bin/env python3
"""SOURCE CONTRACT + EXPLICIT FAKE MODEL ONLY; no Objective-C execution/device proof.
Run: python3 Tests/check-home-channel-preferences.py
"""
from pathlib import Path
from types import MappingProxyType
from itertools import permutations
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
HEADER = (ROOT / 'Sources/KS999HomeChannelPreferences.h').read_text()
SOURCE = (ROOT / 'Sources/KS999HomeChannelPreferences.m').read_text()
HIDDEN = 'com.ygxmm.ks999.hidden_home_channel_ids'
SORT = 'com.ygxmm.ks999.hide_home_channel_sort'
NOTE = 'com.ygxmm.ks999.home_channel_preferences_changed'


DIRECTORY = (ROOT / 'Sources/KS999HomeChannelDirectory.m').read_text()
RUNTIME = (ROOT / 'Sources/KS999HomeChannelRuntime.m').read_text()
READER = DIRECTORY[DIRECTORY.index('static BOOL HCABI'):]


def reader_section(start, end):
    return READER[READER.index(start):READER.index(end, READER.index(start))]


def section(start, end):
    return SOURCE[SOURCE.index(start):SOURCE.index(end, SOURCE.index(start))]


def directory_body(signature):
    start = DIRECTORY.index('{', DIRECTORY.index(signature))
    depth = 0
    for match in re.finditer(r'[{ }]', DIRECTORY[start:]):
        token = match.group()
        if token == '{': depth += 1
        elif token == '}':
            depth -= 1
            if depth == 0: return DIRECTORY[start:start + match.start() + 1]
    raise AssertionError('unclosed ' + signature)


class SourceContract(unittest.TestCase):
    """Text/structure assertions, NOT compilation or production-path tests."""
    def test_exact_public_exports_and_c_linkage(self):
        names = re.findall(r'FOUNDATION_EXPORT\s+[^;]+?\b(KS999\w+|ks999_\w+)\s*(?:\(|;)', HEADER)
        self.assertEqual(set(names), {
            'KS999HiddenHomeChannelIDsKey', 'KS999HomeChannelSortHiddenKey',
            'KS999HomeChannelPreferencesDidChangeNotification', 'ks999_homeChannelCatalog',
            'ks999_hiddenHomeChannelIDs', 'ks999_isHomeChannelHidden',
            'ks999_setHomeChannelHidden', 'ks999_isHomeChannelSortHidden',
            'ks999_setHomeChannelSortHidden'})
        self.assertEqual(len(names), 9)
        self.assertIn('#import "KS999HomeChannelPreferences.h"', SOURCE)
        for key in (HIDDEN, SORT, NOTE):
            self.assertEqual(SOURCE.count('@"' + key + '"'), 1)

    def test_no_old_preferences_or_runtime_writes(self):
        for forbidden in ('KS999Config', 'simplify_home', 'SimplifiedEnabled',
                          'MSHook', 'substrate', 'method_exchange', 'setHidden:',
                          'p_shouldBeginScrollGesture', 'registerDefaults', 'synchronize]'):
            self.assertNotIn(forbidden, SOURCE)
        self.assertEqual(len(re.findall(r'\bsetObject:', SOURCE)), 1)
        self.assertEqual(len(re.findall(r'\bsetBool:', SOURCE)), 1)

    def test_readers_do_not_persist(self):
        read = section('static NSSet<NSString *> *HCReadHiddenLocked', 'static void HCNotify')
        self.assertNotIn('setObject:', read)
        self.assertNotIn('setBool:', read)
        self.assertIn('objectForKey:KS999HiddenHomeChannelIDsKey', read)
        self.assertIn('if (!identifier) { *valid = NO; return [NSSet set]; }', read)
        self.assertIn('return [ids copy]', read)
        self.assertIn('return [raw isKindOfClass:NSNumber.class] ? [raw boolValue] : NO', read)

    def test_whole_id_validation(self):
        code = section('static NSString *HCIdentifier', 'static NSSet<NSString *> *HCReadHiddenLocked')
        for token in ('NSString.class', 'strlen(bytes) != text.length', 'strtoll',
                      'ERANGE', 'bytes[i] <', 'stringWithFormat:@"%lld"'):
            self.assertIn(token, code)

    def test_hidden_transaction_guards_and_sorted_target_write(self):
        code = section('BOOL ks999_setHomeChannelHidden', 'BOOL ks999_isHomeChannelSortHidden')
        for token in ('if (!NSThread.isMainThread || !ks999_homeChannelCatalogIsConfirmed()) return NO',
                      'if (!key) return NO',
                      'ks999_homeChannelCatalog()', 'if (!catalog.count) return NO',
                      'if (![known containsObject:key]) return NO', '@synchronized (HCLock())',
                      'HCReadHiddenLocked(&valid)', 'if (!valid) return NO',
                      'if (hidden) [after addObject:key]; else [after removeObject:key]',
                      '[visible minusSet:after]', 'if (!visible.count) return NO',
                      'sortedArrayUsingSelector:@selector(compare:)', 'forKey:KS999HiddenHomeChannelIDsKey'):
            self.assertIn(token, code)
        self.assertNotIn('HomeChannelSortHiddenKey', code)
        self.assertRegex(code, r'\n    }\n    if \(changed\) HCNotify\(\);')

    def test_sort_is_independent_main_only(self):
        code = SOURCE[SOURCE.index('void ks999_setHomeChannelSortHidden'):]
        self.assertIn('if (!NSThread.isMainThread) return', code)
        self.assertIn('forKey:KS999HomeChannelSortHiddenKey', code)
        self.assertNotIn('ks999_homeChannelCatalog', code)
        self.assertNotIn('HiddenHomeChannelIDsKey', code)
        self.assertRegex(code, r'\n    }\n    if \(changed\) HCNotify\(\);')

    def test_main_notification_has_no_stale_payload(self):
        code = section('static void HCNotify', 'NSSet<NSString *> *ks999_hiddenHomeChannelIDs')
        self.assertIn('dispatch_async(dispatch_get_main_queue()', code)
        self.assertIn('postNotificationName:KS999HomeChannelPreferencesDidChangeNotification object:nil', code)
        self.assertNotIn('userInfo:', code)
        self.assertNotIn('@synchronized', code)

    def test_private_abi_is_instance_checked(self):
        code = reader_section('static BOOL HCABI', 'static BOOL HCExact')
        self.assertIn('class_getInstanceMethod(object_getClass(object), selector)', code)
        self.assertIn('strcmp(method_getTypeEncoding(method), types)', code)
        self.assertIn('if (!HCABI(object, selector, "@16@0:8")) return nil', code)
        self.assertIn('if (!HCABI(object, selector, "q16@0:8")) return NO', code)
        self.assertEqual(code.count('objc_msgSend'), 2)
        self.assertNotIn('class_getClassMethod', code)

    def test_owner_members_order_and_selection(self):
        code = directory_body('HCCatalogForBox')
        for token in ('HCExact(box, @"KSCubeBoxViewController")', 'box.parentViewController',
                      'HCExact(root, @"KSCubeRootViewController")', 'boxPage != 1', 'rootPage != 200',
                      'HCExact(top, @"KSCubeRFTopBarView")', 'HCObject(top, @"boxVC") != box',
                      'HCObject(box, @"boxBarView")', '(boxView.window && boxView.window != window)',
                      '(rootView.window && rootView.window != window)',
                      '([top window] && [top window] != window)',
                      '[selected parentViewController] != box',
                      '@"viewItems"', '@"selectedIndex"',
                      'itemPage != selectedPage', 'HCUnder(item, top)', 'containsObject:identity',
                      '@"cubeBoxPageConfig"', '@"cubePageConfig"',
                      '![a isEqualToArray:b]'):
            self.assertIn(token, code)
        self.assertNotIn('HCObject(root, @"selectedVC") != box', code)
        self.assertIn('if (!boxView || !rootView', code)

    def test_catalog_titles_are_real_copied_and_bounded(self):
        code = reader_section('static NSArray<NSDictionary<NSString *, id> *> *HCEntries', 'static NSArray<NSDictionary<NSString *, id> *> *HCCatalogForBox')
        for token in ('@"childrenConfig"', '[children count] < 1', '[children count] > 32',
                      '[children count] != items.count', 'childPage != itemPage',
                      'containsObject:identifier', '@"barConfig"', 'HCObject(barConfig, @"title")',
                      'initWithString:title', 'return [entries copy]'):
            self.assertIn(token, code)
        self.assertNotIn('推荐', DIRECTORY)
        self.assertNotIn('关注', DIRECTORY)
        self.assertNotIn('商城', DIRECTORY)

    def test_native_order_is_preserved_with_one_to_thirty_two_items(self):
        entries = directory_body('HCEntries')
        owner = directory_body('HCCatalogForBox')
        direct = directory_body('ks999_readLiveHomeChannelCatalog')
        for token in ('[children count] < 1', '[children count] > 32',
                      'for (NSUInteger i = 0; i < [children count]; i++)',
                      'id child = children[i], item = items ? items[i] : nil',
                      '(items && (!HCPage(item', 'childPage != itemPage',
                      'HCObject(barConfig, @"title")', 'return [entries copy]'):
            self.assertIn(token, entries)
        for token in ('children.count > 32', 'candidatePage != 1', 'if (config) return @[];',
                      'index = (long long)i;', 'children[(NSUInteger)index] != config', 'nodes[@(index)]',
                      'HCEntries(config, nil)', 'return HCCatalogForBox(box, window)'):
            self.assertIn(token, direct)
        self.assertIn('HCEntries(boxConfig, items)', owner)
        self.assertNotRegex(DIRECTORY, r'sort(?:ed|Using)|reverseObjectEnumerator|count\\]\\s*[!=]=\\s*5')

    def test_complete_native_catalog_not_filtered_by_hidden_preferences(self):
        # Complete native config remains independent of channel preference values.
        for forbidden in ('ks999_hiddenHomeChannelIDs', 'ks999_isHomeChannelHidden',
                          'KS999HiddenHomeChannelIDsKey', 'minusSet:'):
            self.assertNotIn(forbidden, DIRECTORY)

    def test_runtime_management_catalog_precedes_native_fallback(self):
        self.assertIn('#import "KS999HomeChannelRuntime.h"', DIRECTORY)
        owner = directory_body('HCCatalogForBox')
        managed = owner.index('ks999_homeChannelRuntimeCatalog(box, currentConfig)')
        fallback = owner.index('HCEntries(boxConfig, items)')
        self.assertLess(managed, fallback)
        self.assertIn('if (managed != nil)', owner)
        self.assertIn('return managed;', owner)
        self.assertNotIn('managed.count', owner)

    def test_catalog_read_only_uses_only_bound_root_config_and_map(self):
        code = directory_body('ks999_readLiveHomeChannelCatalog')
        owner = directory_body('HCCatalogForBox')
        self.assertIn('HCEntries(boxConfig, items)', owner)
        for token in ('ks999_homeChannelRoot()', 'root.transitionCoordinator',
                      'index = (long long)i;', 'children[(NSUInteger)index] != config',
                      'ks999_boundHomeChannelBox(root)', 'HCObject(root, @"subNodesMap")',
                      'nodes[@(index)]', 'box.parentViewController != root',
                      'ks999_homeChannelRuntimeCatalog(box, config)', 'HCEntries(config, nil)'):
            self.assertIn(token, code)
        self.assertIn('HCPage(selected, @"cubePageId", &selectedPage)', owner)
        reachable = code + directory_body('HCEntries')
        for forbidden in ('controller.childViewControllers', 'controller.presentedViewController',
                          'childViewControllers', 'viewControllers', 'HCVisit', 'RVisit', 'RDiscover',
                          'subviews', 'loadViewIfNeeded', 'valueForKey:', 'objc_setAssociatedObject'):
            self.assertNotIn(forbidden, DIRECTORY + RUNTIME)
        self.assertNotRegex(reachable, r'\b(?:setObject:|setBool:|setHidden:|setFrame:)')
        self.assertIn('if (!HCABI(object, selector, "@16@0:8")) return nil;', READER)
        self.assertIn('if (!HCABI(object, selector, "q16@0:8")) return NO;', READER)


# Everything below is an independent Python FAKE, not a bridge to Objective-C.
def canonical(value):
    return (isinstance(value, str) and re.fullmatch(r'-?(?:0|[1-9][0-9]*)', value, re.ASCII)
            is not None and -(2 ** 63) <= int(value) < 2 ** 63 and str(int(value)) == value)


class FakePreferences:
    def __init__(self, catalog=('10', '20', '30'), defaults=None):
        self.catalog = tuple(catalog)
        self.defaults = dict(defaults or {})
        self.writes = []
        self.pending = []
        self.locked = False
        self.observed = []

    def read_hidden(self):
        raw = self.defaults.get(HIDDEN)
        if raw is None:
            return frozenset(), True
        if not isinstance(raw, list) or not all(canonical(x) for x in raw):
            return frozenset(), False
        return frozenset(raw), True

    def read_sort(self):
        value = self.defaults.get(SORT)
        return bool(value) if isinstance(value, (bool, int, float)) else False

    def _write(self, key, value):
        assert self.locked
        self.defaults[key] = value
        self.writes.append((key, value))

    def _notify(self):
        assert not self.locked
        self.pending.append(lambda: self.observed.append((self.read_hidden()[0], self.read_sort())))

    def hide(self, identifier, hidden, main=True):
        if not main or not canonical(identifier) or not self.catalog or identifier not in self.catalog:
            return False
        changed = False
        self.locked = True
        try:
            before, valid = self.read_hidden()
            if not valid:
                return False
            after = set(before)
            (after.add if hidden else after.discard)(identifier)
            if not set(self.catalog) - after:
                return False
            changed = after != before
            if changed:
                self._write(HIDDEN, sorted(after))
        finally:
            self.locked = False
        if changed:
            self._notify()
        return True

    def sort(self, hidden, main=True):
        if not main:
            return
        self.locked = True
        changed = self.read_sort() != bool(hidden)
        if changed:
            self._write(SORT, bool(hidden))
        self.locked = False
        if changed:
            self._notify()

    def drain_main(self):
        while self.pending:
            self.pending.pop(0)()


def fake_directory(pages=(10, 20, 30), titles=('真甲', '真乙', '真丙'), items=None,
                   selected_index=0, selected_page=10, owner=True, abi=True,
                   reachable=True, loaded=True, window='current',
                   box_owner='home', top_owner='home', config_owner='home'):
    """Invented fixtures, explicitly NOT a real channel/page mapping.
    window=None models a loaded home detached by push, not an unowned home.
    """
    if (not reachable or not loaded or window not in (None, 'current') or
            box_owner != top_owner or box_owner != config_owner):
        return ()
    if not owner or not abi or not 1 <= len(pages) <= 32 or len(set(pages)) != len(pages):
        return ()
    items = tuple(pages if items is None else items)
    if (items != tuple(pages) or len(titles) != len(pages) or
            not 0 <= selected_index < len(items) or items[selected_index] != selected_page or
            any(not isinstance(t, str) or not t.strip() for t in titles)):
        return ()
    return tuple(MappingProxyType({'id': str(p), 'title': t}) for p, t in zip(pages, titles))


class ExplicitFakeModel(unittest.TestCase):
    """Rule examples against Python fakes; do not certify the native implementation."""
    def test_missing_keys_are_false_read_only(self):
        p = FakePreferences(defaults={'old.unrelated': True})
        original = dict(p.defaults)
        self.assertEqual(p.read_hidden(), (frozenset(), True))
        self.assertFalse(p.read_sort())
        self.assertEqual(p.defaults, original)
        self.assertEqual(p.writes, [])
        self.assertEqual(p.pending, [])

    def test_at_least_one_remains_and_failure_has_no_effects(self):
        p = FakePreferences()
        self.assertTrue(p.hide('10', True))
        self.assertTrue(p.hide('20', True))
        before = (dict(p.defaults), list(p.writes), len(p.pending))
        self.assertFalse(p.hide('30', True))
        self.assertEqual((p.defaults, p.writes, len(p.pending)), before)
        self.assertEqual(set(p.catalog) - p.read_hidden()[0], {'30'})

    def test_unknown_ids_never_added_or_unhidden(self):
        p = FakePreferences(defaults={HIDDEN: ['999']})
        self.assertFalse(p.hide('999', True))
        self.assertFalse(p.hide('999', False))
        self.assertTrue(p.hide('10', True))
        self.assertEqual(p.read_hidden()[0], {'999', '10'})
        self.assertEqual(p.defaults[HIDDEN], ['10', '999'])

    def test_restore_visible_and_idempotence(self):
        p = FakePreferences(defaults={HIDDEN: ['10', '20']})
        self.assertTrue(p.hide('10', False))
        self.assertEqual(p.read_hidden()[0], {'20'})
        writes = list(p.writes)
        self.assertTrue(p.hide('10', False))
        self.assertEqual(p.writes, writes)

    def test_empty_catalog_refuses_all_hide_writes_but_sort_works(self):
        p = FakePreferences(catalog=())
        self.assertFalse(p.hide('10', True))
        self.assertFalse(p.hide('10', False))
        p.sort(True)
        self.assertEqual(p.writes, [(SORT, True)])

    def test_invalid_whole_input_refuses_write(self):
        for raw in ('10', ['10', 20], ['10', '02'], ['10', 'x'], {'10'}, [None]):
            with self.subTest(raw=raw):
                p = FakePreferences(defaults={HIDDEN: raw})
                self.assertEqual(p.read_hidden(), (frozenset(), False))
                self.assertFalse(p.hide('20', True))
                self.assertEqual(p.writes, [])
                self.assertEqual(p.defaults[HIDDEN], raw)

    def test_invalid_identifier_no_write(self):
        for value in (None, 10, '', '+10', '010', ' 10', '10 ', '١٠', '1.0', '-0',
                      '9223372036854775808', '10\x00'):
            with self.subTest(value=value):
                p = FakePreferences()
                self.assertFalse(p.hide(value, True))
                self.assertEqual(p.writes, [])
        self.assertTrue(canonical('-9223372036854775808'))
        self.assertTrue(canonical('9223372036854775807'))

    def test_catalog_changes_use_fresh_membership(self):
        p = FakePreferences(defaults={HIDDEN: ['10']})
        p.catalog = ('10', '40', '50')
        self.assertFalse(p.hide('20', True))
        self.assertTrue(p.hide('40', True))
        self.assertFalse(p.hide('50', True))
        self.assertTrue(p.hide('10', False))

    def test_shrunken_catalog_never_silently_repairs_or_hides_last(self):
        p = FakePreferences(defaults={HIDDEN: ['10', '20']})
        p.catalog = ('10', '20', '40')
        self.assertFalse(p.hide('40', True))
        self.assertEqual(p.defaults[HIDDEN], ['10', '20'])
        p.catalog = ('10', '20')
        self.assertFalse(p.hide('10', True))
        self.assertTrue(p.hide('10', False))
        self.assertEqual(p.defaults[HIDDEN], ['20'])

    def test_latest_persisted_snapshot_not_cached(self):
        p = FakePreferences()
        self.assertEqual(p.read_hidden()[0], set())
        p.defaults[HIDDEN] = ['10', '999']
        self.assertTrue(p.hide('20', True))
        self.assertEqual(p.read_hidden()[0], {'10', '20', '999'})

    def test_toggle_writes_only_target_and_preserves_legacy(self):
        old = {'old.simplify': True, 'unrelated': [1, 2]}
        p = FakePreferences(defaults={**old, SORT: True, HIDDEN: ['999']})
        self.assertTrue(p.hide('20', True))
        self.assertEqual([key for key, _ in p.writes], [HIDDEN])
        self.assertTrue(p.read_sort())
        hidden_before = list(p.defaults[HIDDEN])
        p.sort(False)
        self.assertEqual(p.defaults[HIDDEN], hidden_before)
        self.assertEqual(p.defaults['old.simplify'], old['old.simplify'])
        self.assertEqual(p.defaults['unrelated'], old['unrelated'])

    def test_off_main_setters_do_nothing(self):
        p = FakePreferences()
        self.assertFalse(p.hide('10', True, main=False))
        p.sort(True, main=False)
        self.assertEqual(p.defaults, {})
        self.assertEqual(p.pending, [])

    def test_rapid_notifications_read_final_state_outside_lock(self):
        p = FakePreferences()
        self.assertTrue(p.hide('10', True))
        self.assertTrue(p.hide('10', False))
        p.sort(True)
        self.assertFalse(p.locked)
        self.assertEqual(p.observed, [])
        p.drain_main()
        self.assertEqual(p.observed, [(frozenset(), True)] * 3)

    def test_fake_catalog_immutable_and_side_effect_free(self):
        p = FakePreferences()
        before = dict(p.defaults)
        titles = ['真甲', '真乙', '真丙']
        catalog = fake_directory(titles=titles)
        titles[0] = '外部修改'
        self.assertEqual(catalog[0]['title'], '真甲')
        with self.assertRaises(TypeError):
            catalog[0]['title'] = '不能改'
        self.assertEqual(p.defaults, before)
        self.assertEqual(p.writes, [])

    def test_fake_directory_supports_one_two_five_and_other_counts(self):
        for count in (1, 2, 3, 5, 7, 16, 32):
            with self.subTest(count=count):
                pages = tuple(10 + i * 7 for i in range(count))
                titles = tuple(f'假模型标题{i}' for i in range(count))
                result = fake_directory(pages=pages, titles=titles)
                self.assertEqual(tuple(row['id'] for row in result), tuple(map(str, pages)))
                self.assertEqual(tuple(row['title'] for row in result), titles)
        self.assertEqual(fake_directory(pages=(), titles=()), ())
        self.assertEqual(fake_directory(pages=tuple(range(33)), titles=('假',) * 33), ())

    def test_fake_multiple_native_permutations_preserve_id_title_pairing(self):
        pages = (10, 20, 30, 40, 50)
        titles = {p: f'假标题{p}' for p in pages}
        for order in permutations(pages):
            with self.subTest(order=order):
                result = fake_directory(pages=order, titles=tuple(titles[p] for p in order),
                                        selected_index=order.index(30), selected_page=30)
                self.assertEqual(tuple(int(row['id']) for row in result), order)
                self.assertEqual(tuple(row['title'] for row in result), tuple(titles[p] for p in order))

    def test_fake_hidden_binding_does_not_transfer_after_reorder(self):
        p = FakePreferences()
        self.assertTrue(p.hide('20', True))
        for order in permutations((10, 20, 30)):
            catalog = fake_directory(pages=order, titles=tuple(f'假{v}' for v in order),
                                     selected_index=order.index(10))
            p.catalog = tuple(row['id'] for row in catalog)
            row_states = tuple((row['id'], row['id'] in p.read_hidden()[0]) for row in catalog)
            self.assertEqual({key for key, hidden in row_states if hidden}, {'20'})
        self.assertTrue(p.hide('20', False))
        self.assertEqual(p.read_hidden()[0], set())

    def test_fake_dynamic_add_remove_and_return_preserves_unknown_ids(self):
        p = FakePreferences(defaults={HIDDEN: ['20']})
        for order in ((30, 10, 40), (40, 20, 10, 30)):
            catalog = fake_directory(pages=order, titles=tuple(f'假{v}' for v in order),
                                     selected_index=order.index(10))
            p.catalog = tuple(row['id'] for row in catalog)
            if '20' not in p.catalog:
                self.assertFalse(p.hide('20', False))
                self.assertTrue(p.hide('40', True))
                self.assertEqual(p.read_hidden()[0], {'20', '40'})
            else:
                self.assertIn('20', p.read_hidden()[0])
                self.assertTrue(p.hide('20', False))
                self.assertEqual(p.read_hidden()[0], {'40'})

    def test_fake_storage_sort_never_reorders_native_directory(self):
        order = (30, 10, 20, 40)
        titles = tuple(f'假{v}' for v in order)
        catalog = fake_directory(pages=order, titles=titles, selected_index=1)
        p = FakePreferences(catalog=tuple(row['id'] for row in catalog))
        self.assertTrue(p.hide('30', True))
        self.assertTrue(p.hide('10', True))
        self.assertEqual(p.defaults[HIDDEN], ['10', '30'])
        self.assertEqual(p.catalog, ('30', '10', '20', '40'))
        self.assertEqual(tuple(row['id'] for row in catalog), p.catalog)
        self.assertEqual(tuple(row['title'] for row in catalog), titles)

    def test_fake_single_and_two_channel_last_visible_guard(self):
        p = FakePreferences(catalog=('10',))
        self.assertFalse(p.hide('10', True))
        self.assertTrue(p.hide('10', False))
        self.assertEqual(p.writes, [])
        p.catalog = ('20', '10')
        self.assertTrue(p.hide('20', True))
        self.assertFalse(p.hide('10', True))
        self.assertTrue(p.hide('20', False))
        self.assertTrue(p.hide('10', True))
        self.assertEqual(p.read_hidden()[0], {'10'})

    def test_fake_catalog_order_abi_owner_selection_failure(self):
        for kwargs in ({'owner': False}, {'abi': False}, {'items': (20, 10, 30)},
                       {'pages': (10, 10, 30)}, {'pages': (10, 20), 'titles': ('长度不匹配',)},
                       {'selected_index': 3}, {'selected_page': 20},
                       {'titles': ('真甲', '', '真丙')}):
            with self.subTest(kwargs=kwargs):
                self.assertEqual(fake_directory(**kwargs), ())
        self.assertEqual(len(fake_directory()), 3)

    def test_offscreen_loaded_same_owner_still_readable(self):
        self.assertEqual(fake_directory(window=None), fake_directory(window='current'))
        self.assertEqual(len(fake_directory(window=None)), 3)

    def test_changed_owner_or_unreachable_home_is_rejected(self):
        for kwargs in ({'top_owner': 'other'}, {'config_owner': 'other'},
                       {'reachable': False}, {'loaded': False}, {'window': 'other'}):
            with self.subTest(kwargs=kwargs):
                self.assertEqual(fake_directory(window=None, **kwargs)
                                 if 'window' not in kwargs else fake_directory(**kwargs), ())

    def test_fake_multi_owner_disagreement_no_union(self):
        a = fake_directory()
        b = fake_directory(titles=('真甲', '别名', '真丙'))
        def reconcile(candidates):
            if not candidates or any(not c or c != candidates[0] for c in candidates):
                return ()
            return candidates[0]
        self.assertEqual(reconcile([a, a]), a)
        self.assertEqual(reconcile([a, b]), ())
        self.assertEqual(reconcile([a, ()]), ())


if __name__ == '__main__':
    print('LAYER: SOURCE CONTRACT + EXPLICIT PYTHON FAKE MODEL; native/device NOT TESTED', flush=True)
    unittest.main(verbosity=2)
