#!/usr/bin/env python3
"""Source checks for the attached, not-yet-selected home. No UIKit execution."""
from pathlib import Path
import re
import sys
import unittest

root = Path(__file__).resolve().parents[1]
if sys.argv[1:2] == ['--root']:
    root = Path(sys.argv[2]); del sys.argv[1:3]


def read(name):
    return re.sub(r'//[^\n]*|/\*.*?\*/', '', (root / 'Sources' / ('KS999HomeChannel' + name)).read_text(), flags=re.S)


def body(code, name):
    match = re.search(r'\b' + name + r'\([^;{}]*\)\s*\{', code)
    if not match:
        raise AssertionError('missing function ' + name)
    return code[match.end():code.index('\n}', match.end())]


runtime, sort, center = map(read, ['Runtime.m', 'Sort.m', 'Center.m'])


class ReturnContract(unittest.TestCase):
    def test_only_previously_bound_active_window_can_prepare(self):
        guard = body(runtime, 'ks999_canPresentAttachedHomeChannel')
        self.assertIn('ks999_canPresentAttachedHomeChannel(UIView *top);', read('Runtime.h'))
        for term in ('NSThread.isMainThread', 'top != RCurrentTop', 'RCurrentBox', 'RRootWindow',
                     'ks999_homeChannelRoot()', 'RBinding(s)', 's.top != top', 's.root != root',
                     's.box != box', 'root.isBeingDismissed', 'box.isBeingDismissed', 'UISceneActivationStateForegroundActive',
                     'RVisible(root.viewIfLoaded)', 'RVisible(box.viewIfLoaded)', 'RVisible(top)',
                     'CGRectIntersection(topInRoot, root.view.bounds)', 'root.viewIfLoaded.window', 'box.viewIfLoaded.window', 'top.window',
                     'ks999_boundHomeChannelBox(root)'):
            self.assertIn(term, guard)
        for op in ('RBind(', 'RRefreshState(', 'RSetChildren(', 'RSchedule(', 'RRemember('):
            self.assertNotIn(op, guard)

    def test_changing_selection_does_not_revoke_attached_geometry(self):
        for name in ('ks999_homeChannelRootLayout','ks999_refreshHomeChannelsForController'):
            part = body(runtime, name)
            before = part[part.index('page != 1'):part.index('RWasHomeSelected = NO;')]
            self.assertNotIn('ks999_syncHomeChannelCenter', before)
        self.assertIn('ks999_syncHomeChannelCenter(RCurrentTop, NO)', body(runtime, 'RRemember'))
        self.assertIn('RCurrentTop != top) ks999_syncHomeChannelCenter', body(runtime, 'ks999_refreshHomeChannelsForController'))

    def test_prepare_in_same_top_event_before_async_handoff(self):
        changed = body(runtime, 'ks999_homeChannelTopDidChange')
        self.assertNotIn('@"selectedVC"', changed)
        self.assertLess(changed.index('RSyncPresentation(s)'), changed.index('RSchedule(box)'))
        sync = body(runtime, 'RSyncPresentation')
        for term in ('ks999_canPresentAttachedHomeChannel(top)', 's.applied.count < s.full.count',
                     'RBinding(s)', 's.lost', 's.protectionFailed', 'RSame(RGet(s.config, @"childrenConfig"), s.applied)'):
            self.assertIn(term, sync)
        for code in (changed, sync):
            self.assertNotRegex(code, r'RPut\(|RPlan\(|setSelected|setContentOffset|RBind\(')
        update = body(runtime, 'RUpdate')
        self.assertIn('RSyncPresentation(s)', update)
        self.assertIn('RGet(s.root, @"selectedVC") != s.box', body(runtime, 'RIdle'))

    def test_root_update_resumes_suppressed_nested_top_event(self):
        update = body(runtime, 'RUpdate')
        root_branch = update[update.index('if (RRemember(box))'):update.index('long long page = 0;')]
        self.assertIn('RSyncPresentation([RStates objectForKey:RCurrentBox])', root_branch)
        self.assertIn('RCurrentTop.window == RRootWindow', root_branch)
        self.assertLess(root_branch.index('RSyncPresentation('), root_branch.index('RSchedule(box)'))
        self.assertNotRegex(root_branch, r'RBind\(|RPut\(|RPlan\(')

    def test_nonselected_sort_only_after_successful_native_top_callback(self):
        wrap = body(sort, 'HCSWrap')
        self.assertIn('HCSCompleteNative(s, YES)', wrap)
        self.assertLess(wrap.rindex('HCSCallNative('), wrap.index('HCSCompleteNative(s, YES)'))
        self.assertLess(wrap.index('HCSCompleteNative(s, YES)'), wrap.index('ks999_homeChannelTopDidChange(self)'))
        self.assertIn('HCSCompleteNative(s, NO)', body(sort, 'ks999_homeChannelSortSelectionDidSettle'))
        self.assertIn('HCSPass(s, revision, NO)', body(sort, 'ks999_syncHomeChannelSort'))
        self.assertIn('HCSPass(s, s.revision, NO)', body(sort, 'HCSTail'))
        self.assertIn('HCSPass(s, revision, nativeTop)', body(sort, 'HCSCompleteNative'))
        apply = body(sort, 'HCSPass')
        for token in ('BOOL selected = HCSGet(root, @"selectedVC") == box;', 'if (!selected) {',
                      '!nativeTop', 'ks999_homeChannelRoot() != root',
                      'ks999_boundHomeChannelBox(root) != box', 'window.hidden',
                      'ks999_canPresentAttachedHomeChannel(top)'):
            self.assertIn(token, apply)
        self.assertEqual(sort.count('edit.hidden = YES'), 1)
        self.assertEqual(sort.count('MSHookMessageEx('), 3)

    def test_center_does_not_inherit_transition_animation(self):
        write = body(center, 'HCSetCenter')
        self.assertIn('performWithoutAnimation:', write)
        self.assertEqual(center.count('scroll.center = center;'), 1)
        self.assertEqual(center.count('HCSetCenter(scroll, center);'), 2)
        self.assertNotIn('removeAllAnimations', center)
        self.assertNotIn('setAnimationsEnabled:', center)


if __name__ == '__main__':
    unittest.main()
