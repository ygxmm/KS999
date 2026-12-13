#!/usr/bin/env python3
"""Static source contracts + independent Python event examples, NOT ObjC execution.
A missed read is not proof of owner loss. These checks do not establish freshness
between observed native events or detect changes made without a callback.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1] / 'Sources'


def source(module, ext='m'):
    text = (ROOT / f'KS999HomeChannel{module}.{ext}').read_text()
    return re.sub(r'//[^\n]*|/\*.*?\*/', '', text, flags=re.S)


DIRECTORY = source('Directory')
PREFS = source('Preferences')
RUNTIME = source('Runtime')
UI = source('SettingsController')


def body(text, name):
    # Top-level definitions only, not declarations, comments or references.
    match = re.search(r'^[^\s;{}][^;{}\n]*?\b' + re.escape(name) +
                      r'(?=\(|:|\s)[^;{}]*\{(.*?)^}', text, re.M | re.S)
    assert match, name
    return ' '.join(match[1].split())


class SourceContract(unittest.TestCase):
    def test_exports_have_definitions_and_consumers(self):
        for name, module, owner, callers in (
            ('ks999_homeChannelCatalog', 'Preferences', DIRECTORY, [PREFS, UI]),
            ('ks999_homeChannelCatalogIsConfirmed', 'Directory', DIRECTORY, [PREFS, RUNTIME, UI]),
            ('ks999_readLiveHomeChannelCatalog', 'Directory', DIRECTORY, [RUNTIME]),
            ('ks999_acceptHomeChannelCatalog', 'Directory', DIRECTORY, [RUNTIME]),
            ('ks999_invalidateHomeChannelCatalog', 'Directory', DIRECTORY, [RUNTIME]),
            ('ks999_requestHomeChannelCatalog', 'Runtime', RUNTIME, [UI]),
            ('ks999_homeChannelRuntimeCatalog', 'Runtime', RUNTIME, [DIRECTORY]),
        ):
            with self.subTest(name=name):
                self.assertRegex(source(module, 'h'), r'FOUNDATION_EXPORT[^;]+\b' + name + r'\(')
                self.assertTrue(body(owner, name))
                for caller in callers:
                    self.assertRegex(caller, r'\b' + name + r'\(')
        for name in ('KS999HomeChannelCatalogStorageKey', 'KS999HomeChannelCatalogDidChangeNotification'):
            self.assertRegex(source('Directory', 'h'), r'FOUNDATION_EXPORT[^;]+\b' + name + r';')
            self.assertRegex(DIRECTORY, r'\b' + name + r'\s*=\s*@"com\.ygxmm\.ks999\.home_channel_catalog_')
        self.assertNotIn('ks999_readLiveHomeChannelCatalog(', PREFS + UI)
        self.assertNotIn('ks999_acceptHomeChannelCatalog(', PREFS + UI)

    def test_whole_snapshot_validation_and_copy(self):
        identifier = body(DIRECTORY, 'HCCanonicalIdentifier')
        for token in ('NSString.class', 'text.length > 20', 'strlen(bytes) != text.length',
                      'strtoll(bytes, &end, 10)', 'errno == ERANGE', 'end != bytes + strlen(bytes)',
                      'stringWithFormat:@"%lld", value', '[canonical isEqualToString:text] ? text : nil'):
            self.assertIn(token, identifier)
        validate = body(DIRECTORY, 'HCValidatedDirectory')
        for token in ('NSArray.class', 'items.count < 1 || items.count > 32', 'NSDictionary.class',
                      'entry.count != 2', 'HCCanonicalIdentifier(entry[@"id"])', 'entry[@"title"]',
                      '!identifier || [identifiers containsObject:identifier]', 'NSString.class',
                      'title.length > 256', '![title stringByTrimmingCharactersInSet:',
                      'whitespaceAndNewlineCharacterSet', '[identifiers addObject:identifier]',
                      '[identifier copy]', '[title copy]', 'return [copy copy]'):
            self.assertIn(token, validate)
        self.assertNotRegex(validate, r'\b(?:continue|break)\b')

    def test_cold_display_is_not_authority(self):
        load = body(DIRECTORY, 'HCLoadDirectoryLocked')
        for token in ('if (HCDirectoryLoaded) return;', 'objectForKey:KS999HomeChannelCatalogStorageKey',
                      'HCDirectorySnapshot = HCValidatedDirectory(stored) ?: @[];',
                      'HCDirectoryLoaded = YES;', 'HCDirectoryConfirmed = NO;'):
            self.assertIn(token, load)
        for name, value in [('ks999_homeChannelCatalog', 'HCDirectorySnapshot'),
                            ('ks999_homeChannelCatalogIsConfirmed', 'HCDirectoryConfirmed')]:
            read = body(DIRECTORY, name)
            self.assertIn('if (!NSThread.isMainThread) return', read)
            self.assertIn('@synchronized (HCDirectoryLock()) { HCLoadDirectoryLocked(); return ' + value, read)
            self.assertNotRegex(read + load, 'setObject:|readLive|HCVisit|HCNotifyDirectory')

    def test_only_change_persists_and_confirmation_alone_notifies(self):
        accept = body(DIRECTORY, 'ks999_acceptHomeChannelCatalog')
        self.assertIn('if (!NSThread.isMainThread || !catalog) return;', accept)
        self.assertIn('HCValidatedDirectory(catalog); if (!validated.count) return;', accept)
        self.assertLess(accept.index('if (!validated.count)'), accept.index('HCLoadDirectoryLocked();'))
        self.assertIn('changed = ![HCDirectorySnapshot isEqualToArray:validated];', accept)
        self.assertIn('becameConfirmed = !HCDirectoryConfirmed;', accept)
        self.assertIn('if (changed) { HCDirectorySnapshot = validated; '
                      '[NSUserDefaults.standardUserDefaults setObject:validated forKey:KS999HomeChannelCatalogStorageKey]; '
                      '} HCDirectoryConfirmed = YES; } if (changed || becameConfirmed) HCNotifyDirectory();', accept)
        self.assertEqual(DIRECTORY.count('setObject:'), 1)
        self.assertEqual(DIRECTORY.count('HCDirectoryConfirmed = YES;'), 1)
        note = body(DIRECTORY, 'HCNotifyDirectory')
        self.assertIn('dispatch_async(dispatch_get_main_queue()', note)
        self.assertIn('postNotificationName:KS999HomeChannelCatalogDidChangeNotification object:nil', note)
        self.assertNotIn('userInfo:', note)

    def test_invalidation_does_not_erase_or_authorize(self):
        invalidate = body(DIRECTORY, 'ks999_invalidateHomeChannelCatalog')
        self.assertIn('wasConfirmed = HCDirectoryConfirmed; HCDirectoryConfirmed = NO; } '
                      'if (wasConfirmed) HCNotifyDirectory();', invalidate)
        self.assertNotRegex(invalidate, r'HCDirectorySnapshot\s*=|removeObject|setObject:')
        hide = body(PREFS, 'ks999_setHomeChannelHidden')
        self.assertTrue(hide.startswith('if (!NSThread.isMainThread || !ks999_homeChannelCatalogIsConfirmed()) return NO;'))
        self.assertIn('for (NSDictionary *entry in catalog) [known addObject:entry[@"id"]]; '
                      'if (![known containsObject:key]) return NO;', hide)
        self.assertIn('[known mutableCopy]; [visible minusSet:after]; if (!visible.count) return NO;', hide)
        self.assertNotIn('ks999_homeChannelCatalog', body(PREFS, 'ks999_setHomeChannelSortHidden'))

    def test_runtime_owner_loss_and_config_change_invalidate(self):
        self.assertIn('if (s) ks999_invalidateHomeChannelCatalog();', body(RUNTIME, 'RLose'))
        bind = body(RUNTIME, 'RBind')
        self.assertIn('[RRetiredConfigs addObject:old.config]; RLose(old);', bind)
        self.assertLess(bind.index('ks999_invalidateHomeChannelCatalog();'), bind.index('[RStates setObject:'))
        update = body(RUNTIME, 'RUpdate')
        self.assertIn('if (s && (s.config != config || s.lost || s.protectionFailed)) { '
                      'if (s.config != config) RLose(s); else ks999_invalidateHomeChannelCatalog(); }',
                      update[:update.rindex('ROrigUpdate(')])
        self.assertIn('if (!RLease(s) || !RFullValid(s)) { RLose(s); return; }', body(RUNTIME, 'RRefreshOnce'))

    def test_conflicts_never_merge_or_fall_back_to_filtered(self):
        owner = body(DIRECTORY, 'HCCatalogForBox')
        self.assertIn('if (managed != nil) { if (boxConfig && pageConfig && boxConfig != pageConfig) '
                      'return @[]; return managed; }', owner)
        self.assertIn('if ((boxConfig && !a) || (pageConfig && !b) || (a && b && ![a isEqualToArray:b])) return @[];', owner)
        self.assertIn('if (!candidate.count || (*result && ![*result isEqualToArray:candidate])) return NO;',
                      body(DIRECTORY, 'HCVisit'))
        self.assertIn('if (found) { RLose(found); RLose(s); return nil; }', body(RUNTIME, 'RFindConfig'))
        catalog = body(RUNTIME, 'ks999_homeChannelRuntimeCatalog')
        self.assertIn('if (!s) { if (!config) return nil; if ([RRetiredConfigs containsObject:config]) '
                      'return @[]; for (KS999HCRState *other in RStates.objectEnumerator.allObjects) '
                      'if (other.config == config) return @[]; return nil; }', catalog)
        for token in ('(s.lost && !RSame(s.full, s.applied))',
                      'if (other != s && other.config == config) return @[];', 'i < s.full.count',
                      'RGet(s.full[i], @"barConfig")', 's.revision != revision'):
            self.assertIn(token, catalog)
        self.assertNotIn('s.applied[i]', catalog)

    def test_initial_read_and_stable_callbacks_only_retry_unconfirmed(self):
        request = body(RUNTIME, 'ks999_requestHomeChannelCatalog')
        self.assertIn('if (!NSThread.isMainThread) return;', request)
        self.assertIn('ks999_readLiveHomeChannelCatalog(); if (catalog.count) ks999_acceptHomeChannelCatalog(catalog);', request)
        self.assertNotIn('invalidate', request)
        self.assertIn('}]; ks999_refreshHomeChannels(); return YES;', body(RUNTIME, 'ks999_installHomeChannelHooks'))
        for fn, boundary in [('ks999_refreshHomeChannels', 'RDiscover(YES);'),
                             ('ks999_refreshHomeChannelsForController', 'RVisit('),
                             ('RUpdate', 'RBind(box)'), ('RSetChildren', 'ROrigSet(')]:
            code = body(RUNTIME, fn)
            self.assertEqual(code.count('ks999_requestHomeChannelCatalog('), 1, fn)
            self.assertIn('if (!ks999_homeChannelCatalogIsConfirmed()) ks999_requestHomeChannelCatalog();',
                          code[code.rindex(boundary):], fn)
        self.assertIn('if (firstDisplay) [self ks999_requestCatalogIfNeeded];', body(UI, 'ks999_finishAppearance'))
        self.assertIn('!ks999_homeChannelCatalogIsConfirmed()) ks999_requestHomeChannelCatalog();',
                      body(UI, 'ks999_requestCatalogIfNeeded'))

    def test_preferences_do_not_reload_the_list(self):
        changed = body(UI, 'ks999_preferencesChanged')
        self.assertIn('KS999HomeChannelPreferencesDidChangeNotification', changed)
        self.assertIn('[self ks999_syncVisibleSwitches]', changed)
        self.assertNotRegex(changed + body(UI, 'ks999_syncVisibleSwitches'),
                            'reload|ks999_updateCatalogFromSnapshot|ks999_request')
        self.assertIn('![latest isEqualToArray:self.catalog]', body(UI, 'ks999_updateCatalogFromSnapshot'))


# Independent fake. Only the native-source adapter knows whether a list is full;
# completeness cannot be inferred from a well-formed subset of values.
def snapshot(rows):
    if not isinstance(rows, list) or not 1 <= len(rows) <= 32:
        return ()
    values = {}
    for row in rows:
        if not isinstance(row, dict) or row.keys() != {'id', 'title'}:
            return ()
        key, title = row['id'], row['title']
        if (not isinstance(key, str) or not re.fullmatch(r'-?[0-9]{1,19}', key)
                or not -(2**63) <= int(key) < 2**63 or str(int(key)) != key or key in values
                or not isinstance(title, str) or not title.strip() or len(title.encode('utf-16-le')) > 512):
            return ()
        values[key] = title
    return tuple(values.items())


class FakeDirectory:
    def __init__(self, stored=None):
        self.stored = stored
        self.display = snapshot(stored)
        self.confirmed = False
        self.saves = self.notes = self.reads = self.reloads = self.preference_writes = 0
        self.hidden = set()

    def request(self, *owners):
        self.reads += 1
        results = {snapshot(rows) for rows in owners}
        if len(results) != 1 or () in results:
            return
        full = results.pop()
        if self.display != full:
            self.display = full
            self.stored = [dict(id=k, title=t) for k, t in full]
            self.saves += 1
            self.reloads += 1
        elif self.confirmed:
            return
        self.confirmed = True
        self.notes += 1

    def invalidate(self):
        self.notes += int(self.confirmed)
        self.confirmed = False

    def hide(self, key, hidden=True):
        known = set(dict(self.display))
        if not self.confirmed or key not in known:
            return False
        after = self.hidden | {key} if hidden else self.hidden - {key}
        if not known - after:
            return False
        self.preference_writes += int(after != self.hidden)
        self.hidden = after
        return True


def rows(*keys):
    return [dict(id=str(k), title=f'Title {k}') for k in keys]


class FakeNative:
    def __init__(self, cache, full):
        self.cache = cache
        self.full = self.applied = full
        self.config = object()
        self.lost = self.failed = False
        self.retired = set()

    def read_unbound(self, config, visible):
        # A different box may still reference managed or retired filtered input.
        managed = [] if config in self.retired or config is self.config else None
        self.cache.request(visible if managed is None else managed)

    def root_callback(self):
        if not self.cache.confirmed:
            self.cache.request(self.full)

    def update(self, config):
        if self.config is not config:
            self.cache.invalidate()
            self.retired.add(self.config)
            self.config = config
            self.full = self.applied = []
        elif self.lost or self.failed:
            self.cache.invalidate()

    def setter(self, incoming, own=False, nested=False):
        if own:
            self.applied = incoming
            return
        if self.lost or self.failed:
            self.cache.invalidate()
            return
        identity = lambda items: tuple(map(id, items))
        replay = identity(incoming) == identity(self.applied) != identity(self.full)
        if not (nested and replay):
            self.cache.invalidate()
        if not replay:
            self.full = incoming
        self.applied = incoming


class EventModel(unittest.TestCase):
    def test_restore_display_then_confirm_same_without_saving_or_reloading(self):
        original = rows(4, -2)
        cache = FakeDirectory(original)
        self.assertEqual(cache.display, (('4', 'Title 4'), ('-2', 'Title -2')))
        self.assertFalse(cache.confirmed)
        self.assertFalse(cache.hide('4'))
        self.assertEqual((cache.saves, cache.notes, cache.reads), (0, 0, 0))
        native = FakeNative(cache, rows(4, -2))
        native.root_callback()
        native.root_callback()
        self.assertTrue(cache.confirmed)
        self.assertEqual((cache.saves, cache.notes, cache.reads, cache.reloads), (0, 1, 1, 0))
        cache.request(original)
        self.assertEqual((cache.saves, cache.notes), (0, 1))
        self.assertFalse(FakeDirectory(cache.stored).confirmed)

    def test_every_size_and_signed_bound_preserve_order(self):
        for count in range(1, 33):
            keys = [-(2**63), 2**63 - 1, *range(30)][0:count]
            cache = FakeDirectory()
            full = rows(*keys)
            full[0]['title'] = '🍎' * 128
            cache.request(full)
            self.assertEqual([k for k, _ in cache.display], list(map(str, keys)))
            self.assertEqual((cache.saves, cache.notes, cache.confirmed), (1, 1, True))

    def test_invalid_whole_input_neither_overwrites_nor_confirms(self):
        bad = [None, [], {}, rows(*range(33)), rows(1, 1), rows(2) + [None],
               [{'id': '2'}], [{'title': 'x'}], [dict(id='2', title='x', extra='x')]]
        bad.extend(rows(1) + [dict(id=k, title='ok')] for k in
                   [None, False, 2, '', '00', '-0', '01', '+1', ' 1', '1\n', '1\0', '１', '2.5',
                    str(-(2**63)-1), str(2**63), '9' * 5000])
        bad.extend(rows(1) + [dict(id='2', title=t)] for t in
                   [None, 1, [], '', ' \n\t', 'x' * 257, '🍎' * 129])
        for index, invalid in enumerate(bad):
            with self.subTest(index=index):
                cold = FakeDirectory(invalid)
                self.assertEqual((cold.display, cold.confirmed, cold.saves), ((), False, 0))
                self.assertIs(cold.stored, invalid)
                cache = FakeDirectory(rows(10, 11))
                cache.request(invalid)
                self.assertFalse(cache.confirmed)
                self.assertEqual((cache.display, cache.stored), (snapshot(rows(10, 11)), rows(10, 11)))
                self.assertEqual((cache.saves, cache.notes), (0, 0))
                cache.request(rows(10, 11))
                cache.request(invalid)
                self.assertTrue(cache.confirmed)
                self.assertEqual((cache.saves, cache.notes, cache.stored), (0, 1, rows(10, 11)))

    def test_changed_title_and_order_save_once_per_distinct_value(self):
        cache = FakeDirectory()
        full = rows(1, 2)
        for i in range(1, 4):
            cache.request(full)
            cache.request([r.copy() for r in full])
            self.assertEqual((cache.saves, cache.notes, cache.reloads), (i, i, i))
            self.assertEqual(cache.display, snapshot(full))
            self.assertEqual(cache.stored, full)
            if i == 1:
                full[0]['title'] = 'Changed'
            else:
                full.reverse()

    def test_empty_read_vs_owner_loss_and_reconfirmation(self):
        cache = FakeDirectory()
        cache.request(rows(1, 2))
        cache.request([])
        self.assertTrue(cache.confirmed)
        self.assertTrue(cache.hide('1'))
        cache.invalidate()
        cache.invalidate()
        cache.request([])
        self.assertFalse(cache.confirmed)
        self.assertFalse(cache.hide('1', False))
        self.assertEqual((cache.saves, cache.notes, cache.preference_writes), (1, 2, 1))
        self.assertEqual((cache.stored, cache.display), (rows(1, 2), snapshot(rows(1, 2))))
        cache.request(rows(1, 2))
        self.assertTrue(cache.hide('1', False))
        self.assertEqual((cache.saves, cache.notes, cache.reloads), (1, 3, 1))

    def test_only_exact_current_members_may_change_and_last_visible_stays(self):
        cache = FakeDirectory(rows(9, 2))
        cache.hidden = {'9'}
        cache.request(rows(1, 2))
        for key in ('9', '01', 1, '3'):
            self.assertFalse(cache.hide(key))
            self.assertFalse(cache.hide(key, False))
        self.assertTrue(cache.hide('1'))
        self.assertTrue(cache.hide('1'))
        self.assertFalse(cache.hide('2'))
        self.assertEqual((cache.hidden, cache.preference_writes), ({'1', '9'}, 1))
        self.assertEqual((cache.reads, cache.reloads, cache.saves), (1, 1, 1))
        cache.request(rows(2))
        self.assertFalse(cache.hide('1', False))
        self.assertFalse(cache.hide('2'))

    def test_owner_conflicts_compare_full_contents_not_just_ids(self):
        a = rows(1, 2)
        renamed = rows(1, 2)
        renamed[1]['title'] = 'Changed'
        cache = FakeDirectory(rows(4))
        for other in ([], rows(2, 1), rows(1), rows(1, 3), renamed):
            cache.request(a, other)
            self.assertFalse(cache.confirmed)
            self.assertEqual(cache.stored, rows(4))
        cache.request(a, rows(1, 2))
        self.assertEqual((cache.saves, cache.notes, cache.display), (1, 1, snapshot(a)))

    def test_config_replacement_blocks_writes_until_a_new_full_read(self):
        cache = FakeDirectory()
        native = FakeNative(cache, rows(1, 2))
        native.root_callback()
        native.update(native.config)
        self.assertTrue(cache.confirmed)
        native.update(object())
        native.root_callback()  # Empty read cannot undo direct authority loss.
        self.assertEqual((cache.confirmed, cache.stored), (False, rows(1, 2)))
        self.assertFalse(cache.hide('1'))
        native.setter(rows(2, 3))
        native.root_callback()
        self.assertEqual((cache.confirmed, cache.stored), (True, rows(2, 3)))
        self.assertFalse(cache.hide('1'))
        self.assertTrue(cache.hide('3'))

    def test_unbound_box_cannot_recover_filtered_managed_or_retired_config(self):
        cache = FakeDirectory(rows(1, 2))
        native = FakeNative(cache, rows(1, 2))
        old = native.config
        native.read_unbound(old, rows(2))
        self.assertFalse(cache.confirmed)
        native.update(object())
        native.read_unbound(old, rows(2))
        self.assertFalse(cache.confirmed)
        self.assertEqual((cache.saves, cache.stored), (0, rows(1, 2)))
        native.read_unbound(object(), rows(3, 4))
        self.assertTrue(cache.confirmed)

    def test_lost_or_failed_native_events_revoke_read_only_confirmation(self):
        for state in ('lost', 'failed'):
            for event in ('setter', 'update'):
                with self.subTest(state=state, event=event):
                    cache = FakeDirectory()
                    native = FakeNative(cache, rows(1, 2))
                    setattr(native, state, True)
                    cache.request(rows(1, 2))
                    if event == 'setter':
                        native.setter(rows(2, 3))
                    else:
                        native.update(native.config)
                    self.assertFalse(cache.confirmed)
                    self.assertFalse(cache.hide('1'))
                    self.assertEqual((native.full, cache.stored), (rows(1, 2), rows(1, 2)))

    def test_external_replay_refreshes_titles_without_promoting_subset(self):
        cache = FakeDirectory()
        full = rows(1, 2, 3)
        native = FakeNative(cache, full)
        native.root_callback()
        native.setter(full[1:], own=True)
        native.setter(full[1:], nested=True)
        self.assertTrue(cache.confirmed)
        self.assertIs(native.full, full)
        native.root_callback()
        self.assertEqual((cache.reads, cache.notes, cache.saves), (1, 1, 1))
        full[1]['title'] = 'Edited'
        native.setter(full[1:])
        self.assertFalse(cache.confirmed)
        self.assertIs(native.full, full)
        native.root_callback()
        self.assertEqual((cache.stored, cache.saves), (full, 2))
        native.setter(rows(2, 3))  # Different native objects, not a replay.
        self.assertFalse(cache.confirmed)
        native.root_callback()
        self.assertEqual(cache.stored, rows(2, 3))

    def test_same_native_objects_require_new_confirmation_and_titles_are_copied(self):
        cache = FakeDirectory()
        full = rows(1, 2)
        native = FakeNative(cache, full)
        native.root_callback()
        native.setter(full)
        self.assertFalse(cache.confirmed)
        native.root_callback()
        self.assertEqual((cache.notes, cache.saves, cache.reloads), (3, 1, 1))
        full[1]['title'] = 'Changed'
        native.setter(full)
        self.assertFalse(cache.confirmed)
        self.assertEqual((cache.display, cache.stored), (snapshot(rows(1, 2)), rows(1, 2)))
        native.root_callback()
        self.assertEqual((cache.notes, cache.saves, cache.reloads), (5, 2, 2))
        self.assertEqual(cache.display[-1], ('2', 'Changed'))


if __name__ == '__main__':
    unittest.main()
