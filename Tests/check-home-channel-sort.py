#!/usr/bin/env python3
"""Local source contracts + INDEPENDENT FAKE MODEL, NOT Objective-C execution.
No compiler, device, UI runtime, ctypes or production-behaviour claims.
Run: python3 -B Tests/check-home-channel-sort.py
"""
from pathlib import Path
import re
import unittest
import weakref
import sys

ROOT = Path(__file__).resolve().parents[1]
SOURCE = Path(sys.argv.pop(2)) if len(sys.argv) > 2 and sys.argv[1] == '--source' else ROOT / 'Sources/KS999HomeChannelSort.m'
if len(sys.argv) > 1 and sys.argv[1] == '--source':
    sys.argv.pop(1)
M = SOURCE.read_text()
H = (ROOT / 'Sources/KS999HomeChannelSort.h').read_text()
CODE = re.sub(r'//[^\n]*|/\*.*?\*/', '', M, flags=re.S)


class SourceContract(unittest.TestCase):
    def test_exports(self):
        for sig in ('BOOL ks999_installHomeChannelSortHooks(void)',
                    'void ks999_refreshHomeChannelSorts(void)'):
            self.assertIn('FOUNDATION_EXPORT ' + sig + ';', H)
            self.assertIn(sig + ' {', M)

    def test_exact_hooks_and_group_gate(self):
        self.assertEqual(CODE.count('MSHookMessageEx('), 3)
        self.assertIn('"updateEditButtonShowIfNeeded", "cubeBoxPageConfigChildrenUpdate", "didMoveToWindow"', CODE)
        self.assertIn('"v16@0:8"', CODE)
        self.assertLess(CODE.index('if (!HCSABI(top, sel_registerName(names[i])'), CODE.index('MSHookMessageEx('))
        self.assertIn('object_getClass(obj) == cls', CODE)

    def test_only_target_write(self):
        writes = re.findall(r'(\w+)\.hidden\s*=(?!=)\s*([^;]+);', CODE)
        self.assertEqual(writes, [('edit', 'baseline'), ('edit', 'YES')])
        self.assertNotRegex(CODE, r'\.(?:alpha|frame|bounds|transform|contentOffset)\s*=')
        for forbidden in ('setChildrenConfig:', 'setSelectedIndex:', 'gestureRecognizerShouldBegin:',
                          'KS999HomeTopBar', 'ks999_isHomeTopBarSimplifiedEnabled', 'setTransform:', 'setFrame:'):
            self.assertNotIn(forbidden, CODE)
        self.assertNotRegex(CODE, r'\b(?:dispatch_after|NSTimer|CADisplayLink)\b')

    def test_weak_lease_and_edit_identity(self):
        for field in ('top', 'edit', 'parent', 'box', 'root'):
            self.assertRegex(CODE, r'@property\(nonatomic, weak\) [^;]+\*' + field + ';')
        self.assertIn('NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality', CODE)
        lease = CODE[CODE.index('static BOOL HCSLease'):CODE.index('static void HCSLose')]
        for guard in ('edit.superview == parent', 'HCSGet(top, @"editBtn") == edit && HCSEditRoleValid(top, edit)',
                      'box == s.box && root == s.root && config == s.config'):
            self.assertIn(guard, lease)

    def test_shared_edit_role(self):
        self.assertIn('#import "KS999HomeChannelButtons.h"', CODE)
        self.assertNotIn('HCSUnaliased', CODE)
        self.assertEqual(CODE.count('ks999_homeChannelProtectedRight('), 1)
        self.assertIn('return ks999_homeChannelProtectedRight(top, edit, HCSGet(top, @"viewItems"), '
                      'HCSGet(top, @"leftButtons"), HCSGet(top, @"rightButtons")) != nil;',
                      ' '.join(CODE.split()))
        gate = CODE[CODE.index('BOOL ks999_installHomeChannelSortHooks'):CODE.index('MSHookMessageEx(')]
        self.assertIn('@[@"boxVC", @"editBtn", @"viewItems", @"leftButtons", @"rightButtons"]', gate)
        self.assertIn('if (!HCSABI(top, NSSelectorFromString(name), "@16@0:8")) return NO;', gate)
        self.assertEqual(CODE.count('HCSEditRoleValid(top, edit)'), 3)
        apply = CODE[CODE.index('static void HCSPass'):CODE.index('static void HCSTail')]
        self.assertIn('UIView *edit = HCSGet(top, @"editBtn");', apply)
        self.assertIn('!HCSEditRoleValid(top, edit) ||', apply)

    def test_retire_and_publish_before_dispatch(self):
        ret = CODE[CODE.index('static void HCSReturn'):CODE.index('static void HCSPass')]
        self.assertLess(ret.index('s.owned = NO'), ret.index('edit.hidden = baseline'))
        apply = CODE[CODE.index('static void HCSPass'):CODE.index('static void HCSTail')]
        self.assertLess(apply.index('s.owned = YES'), apply.index('edit.hidden = YES'))
        self.assertIn('if (!enabled || s.blocked) return;', apply)
        self.assertIn('if (!HCSCurrent(s, revision) || !valid) return;', apply)

    def test_native_once_per_path_and_no_catch(self):
        wrap = CODE[CODE.index('static void HCSWrap'):CODE.index('static void HCSEdit')]
        self.assertEqual(wrap.count('HCSCallNative(self, cmd, orig);'), 3)
        self.assertEqual(CODE.count('orig(self, cmd);'), 1)  # Single typed dispatch helper.
        self.assertIn('{ HCSCallNative(self, cmd, orig); return; }', wrap)
        self.assertIn('HCSCallNative(self, cmd, orig);\n        return;', wrap)
        self.assertIn('HCSEnhance(s, ^{ HCSReturn(s, revision); });', wrap)
        self.assertIn('HCSCallNative(self, cmd, orig);\n        HCSEnhance', wrap)
        self.assertIn('@finally { s.depth--; }', wrap)
        self.assertIn('if (s.owned) HCSLose(s);', wrap)

    def test_completed_outer_transaction_rebases(self):
        wrap = CODE[CODE.index('static void HCSWrap'):CODE.index('static void HCSEdit')]
        self.assertIn('HCSCompleteNative(s, YES);', wrap)
        self.assertNotIn('if (HCSCurrent(s, revision)) {', wrap)
        complete = CODE[CODE.index('static void HCSCompleteNative'):CODE.index('static void HCSWrap')]
        self.assertIn('++s.revision', complete)
        self.assertIn('HCSOwner(top, &box, &root, &config)', complete)
        self.assertIn('UIView *edit = HCSGet(top, @"editBtn");', complete)
        self.assertIn('HCSUnder(edit, top) && HCSEditRoleValid(top, edit)', complete)

    def test_native_exception_identity_at_every_enhancement_boundary(self):
        self.assertIn('static __thread void *HCSExceptionScopes;', CODE)
        self.assertIn('scope.nativeException = e;', CODE)
        self.assertIn('if (scope.nativeException == e) @throw;', CODE)
        self.assertIn('scope.nativeException = nil;', CODE)
        self.assertEqual(CODE.count('@catch (NSException *e)'), 2)
        self.assertNotIn('@catch (__unused NSException *e)', CODE)
        self.assertNotIn('exceptionWithName:', CODE)

    def test_structural_return_selection_only_on_apply(self):
        owner = CODE[CODE.index('static BOOL HCSOwner'):CODE.index('static KS999HCSortState *HCSState')]
        apply = CODE[CODE.index('static void HCSPass'):CODE.index('static void HCSTail')]
        self.assertNotIn('@"selectedVC"', owner)
        self.assertNotIn('.window', owner)
        self.assertIn('HCSGet(box, @"boxBarView") != top', owner)
        self.assertIn('BOOL selected = HCSGet(root, @"selectedVC") == box;', apply)
        self.assertIn('if (!selected) {', apply)

    def test_native_return_requires_known_bound_active_home(self):
        # RED on the old selected-only path, and on a global nativeTop bypass.
        apply = CODE[CODE.index('static void HCSPass'):CODE.index('static void HCSTail')]
        for guard in ('ks999_homeChannelRoot() != root',
                      'ks999_boundHomeChannelBox(root) != box',
                      'window.hidden || window.alpha <= 0.01',
                      'root.isBeingDismissed || box.isBeingDismissed',
                      '!window.windowScene',
                      'window.windowScene.activationState != UISceneActivationStateForegroundActive',
                      '!ks999_canPresentAttachedHomeChannel(top)'):
            self.assertIn(guard, apply)
        self.assertIn('BOOL selected = HCSGet(root, @"selectedVC") == box;', apply)
        self.assertIn('if (!selected) {', apply)
        self.assertIn('if (!nativeTop ||', apply)
        self.assertIn('box.viewIfLoaded.window != window', apply)
        self.assertIn('root.viewIfLoaded.window != window', apply)
        self.assertLess(apply.index('if (!selected) {'), apply.index('edit.hidden = YES'))
        self.assertIn('if (!HCSCurrent(s, revision) || baseline || !ks999_isHomeChannelSortHidden()) return;', apply)
        self.assertIn('if (!HCSCurrent(s, revision) || !valid) return;', apply)

    def test_native_return_authority_is_stack_local_after_successful_orig(self):
        wrap = CODE[CODE.index('static void HCSWrap'):CODE.index('static void HCSEdit')]
        outer = wrap[wrap.index('s.depth++;'):]
        self.assertLess(outer.index('HCSCallNative(self, cmd, orig);'),
                        outer.index('HCSCompleteNative(s, YES)'))
        self.assertEqual(CODE.count('HCSCompleteNative(s, YES)'), 1)
        self.assertEqual(CODE.count('HCSPass(s, revision, nativeTop)'), 1)
        self.assertIn('HCSPass(s, s.revision, NO)', CODE)  # Tail never inherits permission.
        self.assertIn('HCSPass(s, revision, NO)', CODE)  # Preference/ordinary sync.
        settle = CODE[CODE.index('void ks999_homeChannelSortSelectionDidSettle'):CODE.index('static void HCSWrap')]
        self.assertIn('HCSCompleteNative(s, NO)', settle)
        self.assertNotRegex(CODE, r'@property[^;]*\bnativeTop\b')
        self.assertNotIn('HCSStates.keyEnumerator', CODE)

    def test_selected_home_completion_is_the_only_blocked_reentry(self):
        self.assertIn('FOUNDATION_EXPORT void ks999_homeChannelSortSelectionDidSettle(UIView *top);', H)
        settle = CODE[CODE.index('void ks999_homeChannelSortSelectionDidSettle'):CODE.index('static void HCSWrap')]
        for token in ('HCSOwner(top, &box, &root, &config)', 'HCSGet(root, @"selectedVC") != box',
                      'box.viewIfLoaded.window != top.window', 'root.viewIfLoaded.window != top.window',
                      'root.transitionCoordinator || box.transitionCoordinator',
                      's.config != config', 'HCSCompleteNative(s, NO)'):
            self.assertIn(token, settle)
        self.assertNotIn('HCSStates.keyEnumerator', CODE)
        self.assertIn('ks999_homeChannelSortSelectionDidSettle(top)',
                      (ROOT / 'Sources/KS999HomeChannelRuntime.m').read_text())


        self.assertIn('queue:NSOperationQueue.mainQueue', CODE)
        self.assertIn('dispatch_async(dispatch_get_main_queue()', CODE)
        self.assertIn('ks999_refreshHomeChannelSorts();', CODE)
        self.assertNotIn('note.userInfo', CODE)
        self.assertNotIn('setHomeChannelSortHidden', CODE)
        self.assertIn('if (s.depth) { s.pending = YES; return; }', CODE)


class View:
    def __init__(self, parent=None):
        self.parent = parent
        self.hidden = False
        self.writes = []
        self.callback = None

    def set_hidden(self, value):
        self.hidden = value
        self.writes.append(value)
        if self.callback:
            self.callback(value)


class Top:
    def __init__(self):
        self.parent = View()
        self.edit = View(self.parent)
        self.box, self.root, self.config = View(), View(), View()
        self.menu, self.search = View(self.parent), View(self.parent)
        self.left, self.right = [self.menu], [self.search]
        self.channels = [View(self.parent) for _ in range(3)]
        self.menu_search_geometry = (1, 2, 3, 4)
        self.owner = True
        self.visible = True
        self.selected = True
        self.attached_home = False  # Fixture for Runtime's exact, existing top lease.
        self.known_root, self.bound_box = self.root, self.box
        self.window = View()
        self.root_window = self.box_window = self.window
        self.window_hidden, self.window_alpha = False, 1.0
        self.scene = 'active'
        self.root_dismissed = self.box_dismissed = False

    def protected_right(self, edit):
        # Model the classifier's result using known fixture identities.
        if edit is not self.edit or edit is self.search:
            return None
        if any(item is edit for item in self.left + self.channels):
            return None
        if edit in self.right and (self.right.count(edit) != 1 or self.right.count(self.search) != 1):
            return None
        return [item for item in self.right if item is not edit]


class FakeSort:
    """Explicit serial fake of lease/revision decisions; never loads production code."""
    def __init__(self, top):
        self.top = weakref.ref(top)
        self.enabled = False
        self.owned = self.blocked = self.pending = False
        self.revision = self.depth = self.native_calls = 0
        self.binding = None
        self.baseline = False
        self.scopes = []

    def enhance(self, action):
        scope = [None]
        self.scopes.append(scope)
        try:
            action()
        except Exception as e:
            self.lose()
            if scope[0] is e:
                raise
        finally:
            self.scopes.pop()
            scope[0] = None

    def call_native(self, action):
        self.native_calls += 1
        try:
            action()
        except Exception as e:
            for scope in self.scopes:
                scope[0] = e
            raise

    def lose(self):
        self.owned = False
        self.blocked = True

    def lease(self):
        t = self.top()
        if not t or not self.binding:
            return False
        edit, parent, box, root, config = [r() for r in self.binding]
        return bool(edit and parent and t.owner and t.edit is edit and edit.parent is parent
                    and t.box is box and t.root is root and t.config is config
                    and t.protected_right(edit) is not None)

    def restore(self, rev):
        if not self.owned:
            return
        valid = self.lease()
        edit = self.binding[0]()
        applied = bool(edit and edit.hidden)
        if self.revision != rev:
            return
        if not valid or not applied:
            self.lose()
            return
        self.owned = False  # Retire before setter callback.
        edit.set_hidden(self.baseline)

    def step(self, rev, native_top=False):
        if self.owned:
            if not self.lease() or not self.binding[0]().hidden:
                self.lose()
            elif not self.enabled:
                self.restore(rev)
            return
        if not self.enabled or self.blocked:
            return
        t = self.top()
        if not t or not t.owner or not t.visible or not t.edit.parent:
            return
        attached = (native_top and t.attached_home and t.known_root is t.root
                    and t.bound_box is t.box and t.window is not None
                    and t.root_window is t.window and t.box_window is t.window
                    and not t.window_hidden and t.window_alpha > 0.01
                    and t.scene == 'active' and not t.root_dismissed and not t.box_dismissed)
        if not t.selected and not attached:
            return
        if t.protected_right(t.edit) is None or t.edit.hidden:
            return
        self.binding = tuple(weakref.ref(v) for v in (t.edit, t.edit.parent, t.box, t.root, t.config))
        self.baseline = t.edit.hidden
        if self.revision != rev or not self.lease():
            return
        self.owned = True  # Publish cleanup lease, not future commit authority.
        t.edit.set_hidden(True)

    def tail(self):
        if not self.pending:
            return
        self.pending = False
        self.depth += 1
        try:
            self.enhance(lambda: self.step(self.revision))
        finally:
            self.depth -= 1
        if self.pending and not self.enabled and self.owned:
            self.pending = False
            self.depth += 1
            try:
                self.enhance(lambda: self.restore(self.revision))
            finally:
                self.depth -= 1

    def refresh(self):
        self.revision += 1
        if self.depth:
            self.pending = True
            return
        self.depth += 1
        try:
            self.enhance(lambda: self.step(self.revision))
        finally:
            self.depth -= 1
        self.tail()

    def complete_native(self, native_top=False):
        self.revision += 1
        t = self.top()
        if not t or not t.owner or not t.edit.parent or t.protected_right(t.edit) is None:
            self.lose()
            return
        self.blocked = self.pending = False
        self.step(self.revision, native_top=native_top)

    def selection_settled(self):
        t = self.top()
        if not t or not t.owner or not t.selected or not t.visible or t.root is None:
            return
        self.complete_native()

    def native(self, action=lambda: None):
        self.revision += 1
        revision = self.revision
        if self.depth:
            self.lose()
            self.pending = True
            self.call_native(action)
            return
        self.depth += 1
        try:
            self.enhance(lambda: self.restore(revision))
            if self.owned:
                self.lose()
            self.call_native(action)
            self.enhance(lambda: self.complete_native(native_top=True))
        finally:
            self.depth -= 1
        self.tail()

    def pref(self, value):
        self.enabled = value
        self.refresh()


class IndependentFakeModel(unittest.TestCase):
    def setUp(self):
        self.t = Top()
        self.s = FakeSort(self.t)

    def test_profile_to_home_selection_completes_blocked_lease_without_global_hook(self):
        self.t.selected = False
        self.s.pref(True)
        self.s.native()
        self.assertFalse(self.t.edit.hidden)
        self.assertFalse(self.s.owned)
        self.t.selected = True
        self.s.selection_settled()
        self.assertTrue(self.t.edit.hidden)
        self.assertTrue(self.s.owned)
        self.s.pref(False)
        self.assertFalse(self.t.edit.hidden)
        self.assertEqual(self.t.edit.writes, [True, False])

    def test_bound_return_hides_before_selected_then_settles_once(self):
        self.t.selected = False
        self.t.attached_home = True
        self.s.pref(True)
        self.assertEqual(self.t.edit.writes, [])  # Preferences alone cannot pre-apply.
        self.s.native()
        self.assertTrue(self.t.edit.hidden)
        self.t.selected = True
        self.s.selection_settled()
        self.assertEqual(self.t.edit.writes, [True])
        self.s.pref(False)
        self.assertEqual(self.t.edit.writes, [True, False])

    def test_cancel_and_detach_restore_only_the_same_edit(self):
        self.t.selected = False
        self.t.attached_home = True
        self.s.pref(True)
        self.s.native()
        self.t.visible = False
        self.s.native()
        self.assertFalse(self.s.owned)
        self.assertEqual(self.t.edit.writes, [True, False])
        self.t.visible = True
        self.s.native()
        self.assertTrue(self.t.edit.hidden)
        first = self.t.edit
        self.t.edit = View(self.t.parent)
        self.s.pref(False)
        self.assertEqual(first.writes, [True, False, True])
        self.assertEqual(self.t.edit.writes, [])

    def test_wrong_or_detached_owner_cannot_acquire_early(self):
        self.t.selected = False
        self.s.pref(True)
        for bound, owner, visible in ((False, True, True), (True, False, True), (True, True, False)):
            self.t.attached_home, self.t.owner, self.t.visible = bound, owner, visible
            self.s.native()
            self.assertEqual(self.t.edit.writes, [])

    def test_early_return_rejects_each_unsafe_window_or_foreign_binding(self):
        invalid = {'known_root': View(), 'bound_box': View(), 'window': None,
                   'root_window': View(), 'box_window': View(), 'window_hidden': True,
                   'window_alpha': 0.01, 'scene': 'inactive', 'root_dismissed': True,
                   'box_dismissed': True}
        for field, value in invalid.items():
            with self.subTest(field=field):
                t = Top()
                s = FakeSort(t)
                t.selected, t.attached_home = False, True
                setattr(t, field, value)
                s.pref(True)
                s.native()
                self.assertEqual(t.edit.writes, [])
                self.assertFalse(s.owned)

    def test_no_early_permission_in_refresh_tail_or_selection_settle(self):
        self.t.selected, self.t.attached_home = False, True
        self.s.pref(True)
        self.s.refresh()
        self.s.pending = True
        self.s.tail()
        self.s.selection_settled()
        self.assertEqual(self.t.edit.writes, [])
        self.s.native()
        self.assertEqual(self.t.edit.writes, [True])
        # No saved permission may survive the end of that native transaction.
        self.s.pref(False)
        self.s.pref(True)
        self.s.pending = True
        self.s.tail()
        self.assertEqual(self.t.edit.writes, [True, False])

    def test_early_native_orig_failure_never_runs_post_apply(self):
        self.t.selected, self.t.attached_home = False, True
        self.s.pref(True)
        e = RuntimeError('native sentinel')
        def fail():
            raise e
        with self.assertRaises(RuntimeError) as caught:
            self.s.native(fail)
        self.assertIs(caught.exception, e)
        self.assertEqual(self.t.edit.writes, [])
        self.assertFalse(self.s.owned)
        self.assertEqual(self.s.depth, 0)
        self.assertEqual(self.s.native_calls, 1)

    def test_early_return_last_off_in_orig_and_in_setter_remains_off(self):
        for boundary in ('orig', 'setter'):
            with self.subTest(boundary=boundary):
                t = Top()
                s = FakeSort(t)
                t.selected, t.attached_home = False, True
                s.pref(True)
                if boundary == 'setter':
                    t.edit.callback = lambda value: s.pref(False) if value else None
                s.native(lambda: s.pref(False) if boundary == 'orig' else None)
                self.assertFalse(t.edit.hidden)
                self.assertFalse(s.owned)
                self.assertEqual(t.edit.writes, [] if boundary == 'orig' else [True, False])

    def test_default_off_zero_writes_and_native_once(self):
        self.s.refresh()
        for _ in range(3):
            self.s.native()
        self.assertEqual(self.s.native_calls, 3)
        self.assertEqual(self.t.edit.writes, [])

    def test_five_step_switch_and_only_target(self):
        channels = self.t.channels[:]
        protected = self.t.menu_search_geometry
        # OFF -> ON -> native refresh -> OFF -> ON -> OFF.
        self.s.refresh()
        self.s.pref(True)
        self.assertTrue(self.t.edit.hidden)
        self.s.native()
        self.assertTrue(self.t.edit.hidden)
        self.s.pref(False)
        self.assertFalse(self.t.edit.hidden)
        self.s.pref(True)
        self.assertTrue(self.t.edit.hidden)
        self.s.pref(False)
        self.assertFalse(self.t.edit.hidden)
        self.assertEqual(self.s.native_calls, 1)
        self.assertEqual(self.t.channels, channels)
        self.assertEqual(self.t.menu_search_geometry, protected)
        self.assertEqual(self.t.menu.writes + self.t.search.writes, [])

    def test_edit_migrates_to_right_then_back_under_native_callbacks(self):
        t, s = self.t, self.s
        def shrink():
            t.right = [t.search, t.edit]
            t.edit.parent = t.parent
        strip = View(t.parent)
        def expand():
            t.right = [t.search]
            t.edit.parent = strip
        expand()
        s.pref(True)
        s.native(shrink)
        self.assertTrue(t.edit.hidden and s.owned)
        s.pref(False)
        self.assertFalse(t.edit.hidden or s.owned)
        s.pref(True)
        s.native(expand)
        self.assertTrue(t.edit.hidden and s.owned)
        s.pref(False)
        self.assertEqual(t.edit.writes, [True, False, True, False] * 2)
        self.assertEqual(t.menu.writes + t.search.writes, [])

    def test_no_sort_write_for_unproven_role(self):
        for role in ('duplicate', 'missing_search', 'title', 'search'):
            with self.subTest(role=role):
                t = Top()
                s = FakeSort(t)
                if role == 'duplicate': t.right += [t.edit, t.edit]
                elif role == 'missing_search': t.right = [t.edit]
                elif role == 'title': t.channels.append(t.edit)
                else: t.edit = t.search
                s.pref(True)
                s.native()
                self.assertEqual(t.edit.writes, [])
                self.assertTrue(s.blocked)

    def test_native_baseline_already_hidden_no_write(self):
        self.t.edit.hidden = True
        self.s.pref(True)
        self.s.pref(False)
        self.assertEqual(self.t.edit.writes, [])
        self.assertTrue(self.t.edit.hidden)

    def test_foreign_write_loses_no_reacquire(self):
        self.s.pref(True)
        self.t.edit.hidden = False  # Unknown external writer, unlike native boundary.
        self.s.refresh()
        self.t.edit.hidden = True
        before = self.t.edit.writes[:]
        self.s.pref(False)
        self.s.pref(True)
        self.assertEqual(self.t.edit.writes, before)
        self.assertTrue(self.s.blocked)

    def test_reused_member_parent_and_owner_refuse(self):
        for role in ('member', 'parent', 'box', 'root', 'config'):
            with self.subTest(role=role):
                t = Top()
                s = FakeSort(t)
                s.pref(True)
                old = t.edit
                if role == 'member':
                    t.edit = View(t.parent)
                elif role == 'parent':
                    old.parent = View()
                else:
                    setattr(t, role, View())
                before = old.writes[:]
                s.pref(False)
                self.assertEqual(old.writes, before)
                self.assertTrue(s.blocked)

    def test_alias_roles_rejected(self):
        self.t.left = [self.t.edit]
        self.s.pref(True)
        self.assertEqual(self.t.edit.writes, [])

    def test_offscreen_off_restores_but_on_does_not_hide(self):
        self.s.pref(True)
        self.t.visible = False
        self.s.pref(False)
        self.assertFalse(self.t.edit.hidden)
        before = self.t.edit.writes[:]
        self.s.pref(True)
        self.assertEqual(self.t.edit.writes, before)

    def test_commit_sync_reentry_last_off(self):
        def callback(value):
            if value:
                self.s.pref(False)
        self.t.edit.callback = callback
        self.s.pref(True)
        self.assertFalse(self.t.edit.hidden)
        self.assertFalse(self.s.owned)
        self.assertEqual(self.t.edit.writes, [True, False])

    def test_restore_sync_reentry_last_off(self):
        self.s.pref(True)
        def callback(value):
            if not value:
                self.s.pref(True)
                self.s.pref(False)
        self.t.edit.callback = callback
        self.s.pref(False)
        self.assertFalse(self.t.edit.hidden)
        self.assertFalse(self.s.owned)
        self.assertEqual(self.t.edit.writes, [True, False])

    def test_tail_commit_last_off_cleanup(self):
        self.s.pref(True)
        events = []
        def callback(value):
            events.append(value)
            if not value and len(events) == 1:
                self.s.pref(True)  # Restore queues ON, tail applies.
            elif value:
                self.s.pref(False)  # Tail setter queues final OFF.
        self.t.edit.callback = callback
        self.s.pref(False)
        self.assertEqual(events, [False, True, False])
        self.assertFalse(self.t.edit.hidden)
        self.assertFalse(self.s.owned)

    def test_native_reentry_revokes_old_cleanup(self):
        def callback(value):
            if value:
                self.s.native(lambda: setattr(self.t.edit, 'hidden', False))
        self.t.edit.callback = callback
        self.s.pref(True)
        self.assertFalse(self.t.edit.hidden)
        self.assertTrue(self.s.blocked)
        self.assertEqual(self.s.native_calls, 1)
        self.s.pref(False)
        self.assertEqual(self.t.edit.writes, [True])

    def test_latest_queued_notification_reads_final_pref(self):
        callbacks = [self.s.refresh, self.s.refresh]
        self.s.enabled = True
        self.s.enabled = False
        for callback in callbacks:
            callback()
        self.assertEqual(self.t.edit.writes, [])

    def test_restore_native_reentry_last_off(self):
        self.s.pref(True)
        def callback(value):
            if not value:
                self.s.native()
                self.s.pref(False)
        self.t.edit.callback = callback
        self.s.native()
        self.assertFalse(self.t.edit.hidden)
        self.assertFalse(self.s.owned)
        self.assertFalse(self.s.blocked)  # Successful complete outer transaction requalifies.
        self.assertEqual(self.s.native_calls, 2)

    def test_completed_native_nesting_requalifies_repeatedly(self):
        self.s.pref(True)
        for _ in range(4):
            self.s.native(lambda: self.s.native())
            self.assertTrue(self.t.edit.hidden)
            self.assertTrue(self.s.owned)
            self.assertFalse(self.s.blocked)
        self.assertEqual(self.s.native_calls, 8)

    def test_restore_setter_native_callback_requalifies_on(self):
        self.s.pref(True)
        self.t.edit.callback = lambda value: self.s.native() if not value else None
        for _ in range(3):
            self.s.native()
            self.assertTrue(self.t.edit.hidden)
            self.assertFalse(self.s.blocked)
        self.assertEqual(self.s.native_calls, 6)

    def test_tab_switch_off_restores_and_on_cannot_apply(self):
        self.s.pref(True)
        self.t.selected = self.t.visible = False
        self.s.pref(False)
        self.assertFalse(self.t.edit.hidden)
        before = self.t.edit.writes[:]
        self.s.pref(True)
        self.assertEqual(self.t.edit.writes, before)

    def test_native_exception_identity_all_enhancement_boundaries(self):
        # Commit, restore, outer return/post-native, tail commit/last-OFF cleanup.
        for boundary in ('refresh-apply', 'refresh-return', 'native-return', 'native-apply', 'tail', 'cleanup'):
            with self.subTest(boundary=boundary):
                t = Top()
                s = FakeSort(t)
                e = ValueError('native sentinel')
                def fail():
                    raise e
                def callback(value):
                    s.native(fail)
                if boundary in ('refresh-return', 'native-return', 'cleanup'):
                    s.pref(True)
                t.edit.callback = callback
                if boundary == 'refresh-apply':
                    action = lambda: s.pref(True)
                elif boundary == 'refresh-return':
                    action = lambda: s.pref(False)
                elif boundary in ('native-return', 'native-apply'):
                    s.enabled = True
                    action = s.native
                elif boundary == 'tail':
                    s.enabled = s.pending = True
                    action = s.tail
                else:
                    s.enabled = True
                    s.pending = True
                    def queue_off(value):
                        if value:
                            s.pref(False)
                        else:
                            s.native(fail)
                    # First tail pass returns existing lease then enables tail
                    # apply in a fresh model, forcing cleanup-only native throw.
                    s.owned = False
                    t.edit.hidden = False
                    t.edit.callback = queue_off
                    action = s.tail
                with self.assertRaises(ValueError) as caught:
                    action()
                self.assertIs(caught.exception, e)
                # Post-native apply has already run outer orig once; others
                # throw before outer orig or have only the one nested dispatch.
                self.assertEqual(s.native_calls, 2 if boundary == 'native-apply' else 1)
                self.assertEqual(s.scopes, [])
                self.assertEqual(s.depth, 0)

    def test_enhancement_failure_still_fail_open(self):
        def fail():
            raise ValueError('enhancement-only')
        self.t.edit.callback = lambda value: fail()
        self.s.pref(True)  # Same exception class, but no native provenance.
        self.assertTrue(self.s.blocked)
        self.assertEqual(self.s.scopes, [])

    def test_native_exception_propagates_orig_once(self):
        def fail():
            raise ValueError('native sentinel')
        with self.assertRaisesRegex(ValueError, 'native sentinel'):
            self.s.native(fail)
        self.assertEqual(self.s.native_calls, 1)
        self.assertEqual(self.s.depth, 0)

    def test_registry_model_does_not_retain_owner(self):
        t = Top()
        s = FakeSort(t)
        s.pref(True)
        edit = weakref.ref(t.edit)
        del t
        self.assertIsNone(s.top())
        self.assertIsNone(edit())


if __name__ == '__main__':
    print('LAYER: SOURCE CONTRACT + INDEPENDENT FAKE MODEL (NOT OBJC EXECUTION)', flush=True)
    unittest.main(verbosity=2)
