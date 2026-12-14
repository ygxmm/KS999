#!/usr/bin/env python3
"""Source contract + independent event model; NOT ObjC/C/device execution.
Run from anywhere: python3 -B Tests/check-home-channel-runtime.py
No compiler, networking, App invocation, dependencies or persistent prefs.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
SRC = (ROOT / 'Sources/KS999HomeChannelRuntime.m').read_text()
HEADER = (ROOT / 'Sources/KS999HomeChannelRuntime.h').read_text()


def body(name):
    match = re.search(r'\b' + name + r'\([^;]*?\)\s*\{', SRC, re.S)
    assert match, name
    start = match.end(); depth = 1; end = start
    while depth:
        depth += (SRC[end] == '{') - (SRC[end] == '}'); end += 1
    return SRC[start:end - 1]


class SourceContract(unittest.TestCase):
    def test_public_c_linkage(self):
        for name in ('ks999_installHomeChannelHooks', 'ks999_refreshHomeChannels',
                     'ks999_refreshHomeChannelsForController', 'ks999_homeChannelRuntimeCatalog'):
            self.assertRegex(HEADER, r'FOUNDATION_EXPORT[^;]+\b' + name + r'\(')

    def test_source_delimiters_and_policy_output_commit(self):
        # Lexical structural guard only, NOT an Objective-C parser/compiler.
        # Ignore strings/comments, then catch the previously missing ] at the
        # native-array output expression.
        code = re.sub(r'//[^\n]*|/\*.*?\*/|@?"(?:\\.|[^"\\])*"', '', SRC, flags=re.S)
        stack = []; pairs = {')': '(', ']': '[', '}': '{'}
        for char in code:
            if char in '([{': stack.append(char)
            elif char in pairs:
                self.assertTrue(stack and stack.pop() == pairs[char], 'unbalanced delimiters')
        self.assertEqual(stack, [])
        self.assertIn('[out addObject:s.full[indices[i]]];', body('RPlan'))

    def test_only_two_exact_hooks(self):
        hooks = re.findall(r'MSHookMessageEx\(([^;]+)\);', SRC)
        self.assertEqual(len(hooks), 2)
        self.assertIn('config, setter, (IMP)RSetChildren', hooks[0])
        self.assertIn('box, update, (IMP)RUpdate', hooks[1])
        self.assertIn('RClassABI(config, setter, "v24@0:8@16")', SRC)
        self.assertIn('RClassABI(box, update, "v24@0:8@16")', SRC)

    def test_no_forbidden_write_routes(self):
        for pattern in (r'setHidden:', r'setFrame:', r'setTransform:', r'setContentOffset:',
                        r'setSelectedIndex:', r'KSCubeTreeConfigration', r'copyWithZone:',
                        r'addGestureRecognizer:', r'NSTimer', r'dispatch_after', r'p_loadData'):
            self.assertNotRegex(SRC, pattern)
        self.assertNotRegex(SRC, r'\.(hidden|alpha|frame|transform|contentOffset)\s*=')

    def test_single_policy_and_no_catalog_recursion(self):
        self.assertEqual(SRC.count('ks999_homeChannelPlan('), 1)
        self.assertNotIn('ks999_homeChannelCatalog(', SRC)
        catalog = body('ks999_homeChannelRuntimeCatalog')
        self.assertNotIn('RRefresh', catalog)
        self.assertNotIn('RLose(', catalog)
        self.assertIn('s.full[i]', catalog)
        self.assertIn('return nil;', catalog)
        self.assertIn('return @[];', catalog)

    def test_orig_boundary_not_in_preparation_catch(self):
        setter = body('RSetChildren')
        self.assertEqual(setter.count('ROrigSet('), 2)  # off-main OR common boundary
        self.assertLess(setter.index('outgoing = input; enhanced = NO;'), setter.rindex('ROrigSet('))
        self.assertIn('@throw exception;', setter)
        self.assertEqual(body('RUpdate').count('ROrigUpdate('), 2)

    def test_ownership_busy_revision_and_replay(self):
        for token in ('s.nativeDepth', 's.ownDepth', 's.updateDepth', 's.revision != revision',
                      'RRetiredConfigs', 'pan.view == scroll', 'pan.delegate == (id)scroll',
                      '!scroll.tracking', '!scroll.dragging', '!scroll.decelerating',
                      'RSame(input, s.applied) && !RSame(input, s.full)'):
            self.assertIn(token, SRC)
        setter = re.sub(r'//[^\n]*|/\*.*?\*/', '', body('RSetChildren'), flags=re.S)
        # A native full input can change titles without changing object identity.
        # Only the non-own, non-filtered-replay path may replace the full list.
        guard = setter.index('if (!directOwn && s && !s.lost && !s.protectionFailed) {')
        replay = setter.index('BOOL replay = RSame(input, s.applied) && !RSame(input, s.full);', guard)
        echo = setter.find('s.processing && RSame(input, s.projection)', guard)
        self.assertGreaterEqual(echo, guard, 'in-flight echo must be identified before committing a new revision')
        self.assertLess(echo, replay)
        self.assertNotIn('++s.revision', setter[echo:replay])
        self.assertIn('ks999_invalidateHomeChannelCatalog();', setter[replay:setter.index('if (!replay) {', replay)])
        self.assertRegex(setter[replay:], r'if\s*\(!replay\)\s*\{\s*'
                         r's\.full\s*=\s*input;\s*s\.stamps\s*=\s*stamps;\s*\}')
        self.assertEqual(setter[guard:].count('ks999_invalidateHomeChannelCatalog('), 1)
        self.assertEqual(setter[:guard].count('ks999_invalidateHomeChannelCatalog('), 2)
        directory_guard = setter.index('if (!s && RIsDirectoryConfig(config))')
        self.assertIn('directoryInput = YES;', setter[directory_guard:])
        self.assertLess(directory_guard, setter.index('ROrigSet(config, selector, outgoing);'))

        self.assertIn('if (!directOwn && s && (s.lost || s.protectionFailed)) '
                      'ks999_invalidateHomeChannelCatalog();', ' '.join(setter[:guard].split()))
        self.assertLess(guard, setter.index('ROrigSet(config, selector, outgoing);'))
        for field in ('full', 'stamps'):
            self.assertEqual(len(re.findall(r'\bs\.' + field + r'\s*=(?!=)', setter)), 1)
        self.assertIn('BOOL nested = s.processing || s.ownDepth || s.updateDepth || s.nativeDepth || RUpdateDepth;', setter)
        self.assertIn('if (!replay && !nested && RIdle(s)', setter[replay:])
        self.assertIn('cubePageSubId', SRC)
        self.assertIn('NSPointerFunctionsWeakMemory', SRC)

    def test_geometry_replacement_and_same_setter_rollback(self):
        self.assertIn('toCoordinateSpace:window.screen.coordinateSpace', SRC)
        self.assertIn('RPut(s, s.full)', body('RFinish'))
        self.assertIn('RProtected(s, before)', body('RFinish'))
        self.assertNotIn('valueWithNonretainedObject', body('RButtonMatch'))
        self.assertIn('RPlan(s, selected)', body('RRefreshOnce'))

    def test_callback_and_exception_firewalls(self):
        idle = body('RIdle')
        self.assertIn('"@?16@0:8"', idle)
        self.assertIn('objc_msgSend)(s.config, callback)', idle)
        self.assertIn('!config || [RRetiredConfigs containsObject:config]', body('RBind'))
        self.assertIn('@catch (__unused NSException *exception)', body('RRefreshState'))
        setter = body('RSetChildren')
        tail = setter[setter.index('if (directOwn || !s || s.lost)'):]
        self.assertIn('@finally { s.projection = nil; }', tail)
        self.assertIn('@try', tail)
        self.assertIn('@catch (__unused NSException *exception)', tail)
        self.assertNotIn('@throw', tail)
        self.assertIn('RGet(config, @"parent") != rootConfig', body('RRole'))
        self.assertNotIn('for (id child in rootChildren)', body('RRole'))

    def test_structural_lease_survives_unselected_home(self):
        self.assertIn('RGet(s.root, @"selectedVC") != s.box', body('RIdle'))
        self.assertIn('UIViewController *root = box.parentViewController;', body('RRole'))
        self.assertIn('RExact(root, @"KSCubeRootViewController")', body('RRole'))
        self.assertNotIn('childViewControllers', SRC)
        self.assertNotIn('viewControllers', SRC)

    def test_failed_binding_cannot_rebase_from_rollback_replay(self):
        finish = body('RFinish')
        self.assertLess(finish.index('s.protectionFailed = YES;'), finish.index('RPut(s, s.full)'))
        self.assertIn('@finally { RLose(s); }', finish)
        self.assertIn('s.protectionFailed', body('RRefreshOnce'))
        self.assertIn('!s.protectionFailed', body('RSetChildren'))

    def test_no_false_applied_record_before_write_or_after_failed_rollback(self):
        refresh, setter, finish = body('RRefreshOnce'), body('RSetChildren'), body('RFinish')
        self.assertIn('s.projection = plan;', refresh)
        self.assertIn('s.projection = plan;', setter)
        self.assertNotIn('s.applied = plan', refresh)
        self.assertNotIn('s.applied = outgoing', setter)
        self.assertNotIn('s.processing =', SRC)
        self.assertLess(setter.index('ROrigSet(config, selector, outgoing);'), setter.index('s.applied = actual;'))
        self.assertIn('RSame(actual, outgoing)', setter)
        rollback = finish[finish.index('s.protectionFailed = YES;'):]
        self.assertLess(rollback.index('s.applied = nil;'), rollback.index('RPut(s, s.full);'))
        self.assertNotIn('s.applied = sent', rollback)
        post = rollback[rollback.index('RPut(s, s.full);'):]
        for token in ('RFullValid(s)', 'RCoherent(s, s.full, &restored)', 'RProtected(s, before)',
                      'restored == previous', 's.revision == revision', '!s.lost'):
            self.assertLess(post.index(token), post.index('s.applied = s.full;'))

    def test_observer_once_and_tail_bounded(self):
        self.assertEqual(SRC.count('addObserverForName:'), 1)
        self.assertIn('if (RInstalled) return YES;', SRC)
        self.assertEqual(body('RRefreshState').count('RRefreshOnce(s)'), 2)


class Child:
    def __init__(self, page, title=None, sub=''):
        self.page, self.title, self.sub, self.parent = page, title or str(page), sub, None


def same(a, b):
    return len(a) == len(b) and all(x is y for x, y in zip(a, b))


class Model:
    """Transparent independent enhancement model, not an ObjC interpreter.
    Native callback is synchronous; busy is externally controlled. Selection
    uses the documented retained-ID / valid numeric-index / zero fallback.
    """
    def __init__(self, pages=(12, 2, 3, 4, 55)):
        self.cfg = object(); self.owner = object(); self.retired = set()
        self.full = tuple(Child(p) for p in pages); self.applied = self.full
        self.current = self.full; self.stamps = self.stamp(self.full)
        self.hidden = set(); self.selected = pages[min(2, len(pages)-1)]
        self.rev = 1; self.own = 0; self.processing = False
        self.busy = False; self.root_selected = True; self.pending = False; self.lost = False
        self.protection_failed = False
        self.orig = 0; self.writes = 0; self.callback = None
        self.geometry = (False, 1.0, (0, 0, 32, 32))
        self.button = object()  # deliberately absent from protection comparison
        self.bind_native(self.full)

    def stamp(self, children):
        return tuple((id(c), c.page, c.sub) for c in children)

    def valid(self, children):
        return 1 <= len(children) <= 32 and len({id(c) for c in children}) == len(children) and len({c.page for c in children}) == len(children) and all(c.title.strip() and (c.parent is None or c.parent is self.cfg) for c in children)

    def lease(self):
        return not self.lost and self.cfg not in self.retired and self.owner is not None and self.valid(self.full) and self.stamp(self.full) == self.stamps

    def plan(self):
        result = tuple(c for c in self.full if c.page not in self.hidden)
        return result or tuple(c for c in self.full if c.page == self.selected)[:1] or self.full[:1]

    def bind_native(self, children):
        old_index = next((i for i,c in enumerate(self.current) if c.page == self.selected), 0)
        self.current = tuple(children)
        for c in children: c.parent = self.cfg
        if self.selected not in {c.page for c in children} and children:
            self.selected = children[old_index if old_index < len(children) else 0].page

    def native(self, children, own=False):
        children = tuple(children)
        revision = None
        if not own and not self.lost and not self.protection_failed:
            if not self.valid(children): self.lost = True
            elif self.processing and same(children, self.processing):
                self.pending = True
            else:
                replay = same(children, self.applied) and not same(children, self.full)
                self.processing = False
                self.rev += 1
                revision = self.rev
                if not replay: self.full, self.stamps = children, self.stamp(children)
                self.pending = True
        self.orig += 1
        self.bind_native(children)
        if self.callback:
            callback, self.callback = self.callback, None; callback(self)
        if revision == self.rev and not self.lost and same(self.current, children):
            self.applied = self.current

    def refresh_once(self):
        if self.lost or self.protection_failed:
            return
        if self.processing or self.own or self.busy:
            self.pending = True; return
        if not self.lease() or not (same(self.current, self.applied) or same(self.current, self.full)):
            self.lost = True; return
        if not self.root_selected:
            self.pending = True; return
        self.pending = False; plan = self.plan()
        if same(plan, self.current): self.applied = plan; return
        before, previous = self.geometry, self.selected
        rev = self.rev = self.rev + 1
        self.processing = plan; self.own += 1
        self.writes += 1; self.native(plan, own=True)
        self.own -= 1; self.processing = False
        if self.rev != rev: return
        if not self.lease() or not same(self.current, plan): self.lost = True; return
        retained = previous in {c.page for c in plan}
        if self.geometry == before and (not retained or previous == self.selected):
            self.applied = plan; return
        self.protection_failed = True
        self.applied = None
        try:
            if not self.busy and self.root_selected and not same(plan, self.full):
                self.own += 1
                try:
                    self.writes += 1; self.native(self.full, own=True)
                    if (self.lease() and same(self.current, self.full) and self.geometry == before
                            and previous == self.selected and self.rev == rev):
                        self.applied = self.full
                finally:
                    self.own -= 1
        finally:
            self.lost = True; self.pending = False

    def refresh(self):
        try:
            self.refresh_once()
            if self.pending and not self.lost and not self.busy and not self.processing and not self.own:
                self.refresh_once()  # bounded once, not an event loop
        except RuntimeError:
            self.lost = True; self.processing = False; self.own = 0

    def catalog(self):
        return tuple(c.page for c in self.full) if self.lease() and same(self.current, self.applied) else ()

    def ids(self): return tuple(c.page for c in self.current)


class EventModel(unittest.TestCase):
    def test_default_no_enhanced_write(self):
        m = Model(); m.refresh(); self.assertEqual((m.orig, m.writes), (0, 0))

    def test_stable_order_and_dynamic_unknown(self):
        m = Model(); m.hidden = {4, 999}; m.refresh()
        self.assertEqual(m.ids(), (12, 2, 3, 55)); self.assertEqual(m.orig, 1)

    def test_full_catalog_supports_unhide(self):
        m = Model(); m.hidden = {4}; m.refresh(); self.assertIn(4, m.catalog())
        m.hidden.clear(); m.refresh(); self.assertEqual(m.ids(), (12, 2, 3, 4, 55))

    def test_native_add_delete_and_reorder_latest_baseline(self):
        m = Model(); m.hidden = {4}; m.refresh()
        upstream = (Child(700), Child(4), Child(3)); m.native(upstream); m.refresh()
        self.assertEqual(m.ids(), (700, 3)); m.hidden.clear(); m.refresh()
        self.assertEqual(m.ids(), (700, 4, 3)); self.assertNotIn(12, m.ids())

    def test_applied_replay_does_not_destroy_full(self):
        m = Model(); m.hidden = {4}; m.refresh(); full = m.full
        m.native(m.applied); self.assertIs(m.full, full)
        m.hidden.clear(); m.refresh(); self.assertIn(4, m.ids())

    def test_busy_native_passthrough_then_callback_refresh(self):
        m = Model(); m.busy = True; m.hidden = {4}; m.native(m.full); m.refresh()
        self.assertEqual(m.writes, 0); self.assertIn(4, m.ids()); self.assertTrue(m.pending)
        m.busy = False; m.refresh(); self.assertNotIn(4, m.ids())

    def test_unknown_writer_never_resurrected(self):
        m = Model(); m.hidden = {4}; m.refresh(); m.current = (Child(888),)
        writes = m.writes; m.hidden.clear(); m.refresh()
        self.assertTrue(m.lost); self.assertEqual(m.writes, writes); self.assertEqual(m.ids(), (888,))

    def test_foreign_parent_and_mutated_subid_revoke(self):
        for mutation in ('parent', 'sub'):
            with self.subTest(mutation=mutation):
                m = Model(); m.hidden = {4}; m.refresh(); child = next(c for c in m.full if c.page == 4)
                setattr(child, mutation, object() if mutation == 'parent' else 'new')
                writes = m.writes; m.hidden.clear(); m.refresh()
                self.assertTrue(m.lost); self.assertEqual(m.writes, writes)

    def test_owner_or_config_retirement_no_old_restore(self):
        for change in ('owner', 'config'):
            m = Model(); m.hidden = {4}; m.refresh(); writes = m.writes
            if change == 'owner': m.owner = None
            else: m.retired.add(m.cfg)
            m.hidden.clear(); m.refresh(); self.assertEqual(m.writes, writes); self.assertTrue(m.lost)

    def test_all_hidden_shrink_nonempty_no_pref_write(self):
        m = Model((4, 55)); m.hidden = {4, 55}; m.selected = 55; m.refresh()
        self.assertEqual(m.ids(), (55,)); self.assertEqual(m.hidden, {4, 55})

    def test_hidden_current_native_fallback_and_retained_current(self):
        m = Model(); m.hidden = {3}; m.refresh(); self.assertIn(m.selected, m.ids())
        m = Model(); m.hidden = {4}; m.refresh(); self.assertEqual(m.selected, 3)

    def test_reentrant_last_off_tail_recompute(self):
        m = Model(); m.hidden = {4}
        def off(state):
            state.hidden.clear(); state.refresh()
        m.callback = off; m.refresh()
        self.assertEqual(m.ids(), (12, 2, 3, 4, 55)); self.assertLessEqual(m.writes, 2)

    def test_new_native_revision_cancels_old_completion(self):
        m = Model(); m.hidden = {4}
        m.callback = lambda s: s.native((Child(800), Child(3)))
        m.refresh(); self.assertEqual(m.ids(), (800, 3)); self.assertNotIn(4, m.catalog())

    def test_equivalent_protected_button_replacement_allowed(self):
        m = Model(); m.hidden = {4}; m.callback = lambda s: setattr(s, 'button', object())
        m.refresh(); self.assertFalse(m.lost); self.assertNotIn(4, m.ids())

    def test_echo_must_not_skip_protection_or_claim_early_success(self):
        m = Model(); m.hidden = {12, 55}; baseline = m.geometry
        observed = []
        def echo(s):
            observed.append((s.applied, s.current, s.rev))
            s.native(s.current)
            observed.append((s.applied, s.current, s.rev))
            s.geometry = (False, 1, (20, 0, 32, 32))
            s.callback = lambda n: setattr(n, 'geometry', baseline)
        m.callback = echo; m.refresh()
        self.assertEqual(observed, [(m.full, m.full[1:4], 2)] * 2)
        self.assertTrue(m.lost and m.protection_failed)
        self.assertEqual(m.applied, m.full)
        self.assertEqual((m.current, m.writes, m.orig), (m.full, 2, 3))
        self.assertEqual(m.catalog(), ())

    def test_successful_echo_commits_only_the_confirmed_subset(self):
        m = Model(); m.hidden = {12, 55}; initial = m.full
        m.callback = lambda s: s.native(s.current)
        m.refresh()
        self.assertEqual((m.full, m.applied, m.current), (initial, initial[1:4], initial[1:4]))
        self.assertFalse(m.lost)
        self.assertEqual((m.writes, m.orig, m.rev), (1, 2, 2))
        m.hidden.clear(); m.refresh()
        self.assertEqual((m.writes, m.applied), (2, initial))

    def test_unconfirmed_rollback_does_not_report_a_plan(self):
        for busy in (True, False):
            m = Model(); m.hidden = {12, 55}
            def change(state):
                state.busy = busy
                state.geometry = (True, 0, (0, 0, 32, 32))
            m.callback = change; m.refresh()
            self.assertTrue(m.lost)
            self.assertIsNone(m.applied)
            self.assertEqual(m.writes, 1 if busy else 2)

    def test_true_geometry_failure_rolls_back_once_and_stops(self):
        m = Model(); m.hidden = {4}; m.callback = lambda s: setattr(s, 'geometry', (False, 1, (20, 0, 32, 32)))
        m.refresh(); self.assertTrue(m.lost); self.assertEqual(m.ids(), (12, 2, 3, 4, 55))
        self.assertEqual(m.writes, 2); m.refresh(); self.assertEqual(m.writes, 2)

    def test_rollback_reentry_keeps_native_value_but_stops_same_failed_binding(self):
        m = Model(); m.hidden = {4}
        def move(state):
            state.geometry = (False, 1, (20, 0, 32, 32))
            state.callback = lambda s: s.native((Child(900), Child(3)))
        m.callback = move; m.refresh()
        self.assertEqual(m.ids(), (900, 3)); self.assertTrue(m.lost)
        # New native data wins; it cannot legitimise the failed same binding.
        writes = m.writes; m.hidden.clear(); m.refresh()
        self.assertEqual(m.ids(), (900, 3)); self.assertEqual(m.writes, writes)

    def test_upstream_exception_propagates_own_failure_is_contained(self):
        def fail(state): raise RuntimeError('native test failure')
        m = Model(); m.callback = fail
        with self.assertRaises(RuntimeError): m.native(m.full)
        m = Model(); m.hidden = {4}; m.callback = fail; m.refresh()
        self.assertTrue(m.lost); self.assertEqual(m.writes, 1)

    def test_switching_root_away_back_keeps_unhide_catalog(self):
        m = Model(); m.hidden = {4}; m.refresh(); writes = m.writes
        # Independent fake of the OLD RRole decision; native objects stay bound.
        m.root_selected = False; m.refresh()
        self.assertFalse(m.lost); self.assertEqual(m.writes, writes)
        m.root_selected = True; m.hidden.clear(); m.refresh()
        self.assertIn(4, m.catalog()); self.assertEqual(m.ids(), (12, 2, 3, 4, 55))

    def test_rollback_same_full_replay_never_reopens_failed_binding(self):
        m = Model(); m.hidden = {4}
        def move(s):
            s.geometry = (False, 1, (20, 0, 32, 32))
            s.callback = lambda x: x.native(x.full)
        m.callback = move; m.refresh()
        self.assertTrue(m.lost); self.assertEqual(m.writes, 2)
        self.assertEqual(m.ids(), (12, 2, 3, 4, 55))
        m.refresh(); self.assertEqual(m.writes, 2)

    def test_invalid_empty_duplicate_transparent_not_recaptured(self):
        for children in ((), (Child(3), Child(3))):
            m = Model(); full = m.full; m.native(children)
            self.assertEqual(m.orig, 1); self.assertTrue(m.lost); self.assertIs(m.full, full)


if __name__ == '__main__':
    print('LAYER: source contract + independent Python event model; NOT compiled ObjC, policy C, App or swipe proof.', flush=True)
    unittest.main(verbosity=2)
