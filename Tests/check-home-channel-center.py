#!/usr/bin/env python3
"""Source contracts plus an independent geometry/ownership model; not UIKit execution."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
H = (ROOT / "Sources/KS999HomeChannelCenter.h").read_text()
M = (ROOT / "Sources/KS999HomeChannelCenter.m").read_text()
CODE = re.sub(r"//[^\n]*|/\*.*?\*/", "", M, flags=re.S)


class SourceContract(unittest.TestCase):
    def test_public_contract_and_known_abi_getters(self):
        sig = "void ks999_syncHomeChannelCenter(UIView *top, BOOL active)"
        self.assertIn("FOUNDATION_EXPORT " + sig + ";", H)
        self.assertIn(sig + " {", CODE)
        for name in ("scrollView", "viewItems", "leftButtons", "rightButtons", "editBtn",
                     "editButtonInScrollViewShowed"):
            self.assertIn('@"' + name + '"', CODE)
        self.assertIn("method_getNumberOfArguments(method) != 2", CODE)
        self.assertIn("method_getReturnType(method", CODE)
        self.assertIn("method_getArgumentType(method", CODE)
        self.assertIn("if (state.busy) return;", CODE)
        self.assertIn("if (sortInStrip || edit.superview == scroll", CODE)

    def test_one_container_translation_and_noninterference(self):
        self.assertIn("CGRectGetMidX(top.bounds) - CGRectGetMidX(group)", CODE)
        self.assertIn("center.x += parentShift", CODE)
        self.assertIn("scroll.center = center", CODE)
        self.assertNotRegex(CODE, r"scroll\.(?:frame|contentOffset|contentSize|transform)\s*=(?!=)")
        self.assertNotIn("slideLineView", CODE)
        self.assertNotIn("viewItemsDic", CODE)
        self.assertNotRegex(CODE, r"(?<!\d)(?:57|393)(?!\d)")

    def test_weak_resource_lease_and_safe_gates(self):
        for field in ("top", "scroll", "parent"):
            self.assertRegex(CODE, r"@property \(nonatomic, weak\) [^;]+\*" + field + r";")
        self.assertIn("NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality", CODE)
        self.assertIn("fabs(scroll.center.x - state.expectedX) <= 0.5", CODE)
        self.assertIn("center.x = state.originX", CODE)
        for gate in ("scroll.contentSize.width > scroll.bounds.size.width + 0.5",
                     "fabs(scroll.contentOffset.x) > 0.5", "sortInStrip", "HCFits(top.bounds, candidate)",
                     "parent.clipsToBounds && !HCFits(parentRect, candidate)", "HCOverlaps(candidate, rect)"):
            self.assertIn(gate, CODE)

    def test_no_global_hooks_timers_or_view_tree_search(self):
        for forbidden in ("MSHookMessageEx", "method_setImplementation", "objc_setAssociatedObject",
                          "NSTimer", "CADisplayLink", "dispatch_after", "subviews", "viewItemsDic",
                          "setFrame:"):
            self.assertNotIn(forbidden, CODE)


class Scroll:
    def __init__(self, x=51, width=179, height=103, items=None):
        self.x, self.width, self.height = x, width, height
        self.items = items or [(0, 59), (59, 59), (118, 59)]
        self.origin_x = 0
        self.content_width, self.offset = width, 0
        self.parent = "parent"
        self.sort_in_strip = False
        self.line_x = 72.8
        self.click_x = 59

    def group(self):
        left = min(self.x + x for x, w in self.items)
        right = max(self.x + x + w for x, w in self.items)
        return left, right


class Top:
    def __init__(self, width=393, scroll=None):
        self.width = width
        self.scroll = scroll or Scroll()
        self.left = [(11, 40)]
        self.right = [(294, 40), (342, 40)]  # visible sort and search
        self.visible = True


class Model:
    """Pure fake contract mirroring conservative geometry and write-ownership rules."""
    def __init__(self):
        self.state = {}
        self.writes = 0

    @staticmethod
    def overlap(a, b):
        return min(a[1], b[1]) - max(a[0], b[0]) > .5

    def plan(self, top):
        s = top.scroll
        if not top.visible or s.content_width > s.width + .5 or abs(s.offset) > .5:
            return None
        if s.sort_in_strip:
            return None
        lo, hi = s.group()
        shift = top.width / 2 - (lo + hi) / 2
        candidate = (s.x + shift, s.x + shift + s.width)
        if candidate[0] < -.5 or candidate[1] > top.width + .5:
            return None
        for x, w in top.left + top.right:
            if self.overlap(candidate, (x, x + w)):
                return None
        if any(x < -.5 or x + w > s.width + .5 for x, w in s.items):
            return None
        return shift

    def sync(self, top, active):
        s = top.scroll
        state = self.state.get(id(top))
        owned = state and state[0] is s and state[1] == s.parent and abs(s.x - state[3]) <= .5
        if state and not owned:
            self.state.pop(id(top), None)
            state = None
        if not active:
            if owned:
                s.x = state[2]
                self.writes += 1
            self.state.pop(id(top), None)
            return
        shift = self.plan(top)
        if shift is None:
            if owned:
                s.x = state[2]
                self.writes += 1
            self.state.pop(id(top), None)
            return
        origin = state[2] if owned else s.x
        before = s.x
        if abs(shift) > .25:
            s.x += shift
            self.writes += 1
        if not owned and abs(s.x - origin) <= .25:
            return
        self.state[id(top)] = (s, s.parent, origin, s.x)
        self.last_delta = s.x - before


class GeometryModelTests(unittest.TestCase):
    def setUp(self):
        self.model = Model()

    def test_measured_three_channel_geometry_and_following_line_hit_area(self):
        top = Top()
        before = top.scroll.x
        self.assertEqual(top.scroll.group(), (51, 228))
        self.assertEqual((51 + 228) / 2, 139.5)
        line_before = top.scroll.x + top.scroll.line_x
        click_before = top.scroll.x + top.scroll.click_x
        self.model.sync(top, True)
        self.assertAlmostEqual((sum(top.scroll.group()) / 2), 196.5)
        self.assertEqual(top.scroll.x - before, 57)
        self.assertAlmostEqual(top.scroll.x + top.scroll.line_x - line_before, 57, places=9)
        self.assertEqual(top.scroll.x + top.scroll.click_x - click_before, 57)
        self.assertEqual(top.left, [(11, 40)])
        self.assertEqual(top.right, [(294, 40), (342, 40)])

    def test_return_frames_keep_same_local_anchor_until_selection(self):
        top = Top()
        anchors = top.left[:], top.right[:]
        self.model.sync(top, True)
        original = top.scroll.group(), top.scroll.x + top.scroll.line_x
        self.assertAlmostEqual(sum(top.scroll.group()) / 2, top.width / 2)
        writes = self.model.writes
        # A verified, still-mounted home remains presentation-active while the
        # root's selected page catches up; a cancelled swipe uses the same path.
        for selected in (False, False, False, True):
            attached_home = True
            active = selected or (attached_home and top.visible)
            self.assertTrue(active)
            self.model.sync(top, active)
            self.assertEqual((top.scroll.group(), top.scroll.x + top.scroll.line_x), original)
            self.assertEqual((top.left, top.right), anchors)
            self.assertEqual(self.model.writes, writes)
        self.model.sync(top, False)  # Actual detach, unlike selection loss.
        self.assertEqual(top.scroll.x, 51)

    def test_one_two_and_reordered_variable_width_items(self):
        fixtures = [([(0, 36)], 230), ([(0, 41), (41, 52)], 250),
                    ([(4, 31), (119, 28), (43, 67), (154, 49)], 301)]
        for items, width in fixtures:
            strip_width = max(80, max(x + w for x, w in items) + 12)
            top = Top(width=width, scroll=Scroll(width=strip_width, items=items))
            top.left, top.right = [], []
            self.model.sync(top, True)
            lo, hi = top.scroll.group()
            self.assertAlmostEqual((lo + hi) / 2, width / 2)

    def test_width_change_uses_new_layout_and_restores_native_baseline(self):
        top = Top()
        self.model.sync(top, True)
        self.model.sync(top, False)
        top.width = 430
        top.right = [(331, 40), (379, 40)]
        top.scroll.x = 51  # new native layout before parent requests centering
        self.model.sync(top, True)
        self.assertAlmostEqual(sum(top.scroll.group()) / 2, 215)
        self.assertEqual(top.scroll.x, 126.5)
        self.model.sync(top, False)
        self.assertEqual(top.scroll.x, 51)

    def test_visible_sort_inside_strip_and_unusable_geometry_are_protected(self):
        top = Top()
        top.scroll.sort_in_strip = True
        self.model.sync(top, True)
        self.assertEqual(top.scroll.x, 51)
        top.scroll.sort_in_strip = False
        top.left = [(120, 20)]  # would overlap the candidate title container
        self.model.sync(top, True)
        self.assertEqual(top.scroll.x, 51)
        top.left = [(11, 40)]
        top.scroll.content_width = 220
        self.model.sync(top, True)
        self.assertEqual(top.scroll.x, 51)
        top.scroll.content_width = top.scroll.width
        top.scroll.items = [(0, 190)]
        self.model.sync(top, True)
        self.assertEqual(top.scroll.x, 51)
        narrow = Top(width=200, scroll=Scroll(width=240))
        narrow.left, narrow.right = [], []
        self.model.sync(narrow, True)
        self.assertEqual(narrow.scroll.x, 51)

    def test_live_retained_group_change_recenters_without_changing_original_anchor(self):
        top = Top()
        self.model.sync(top, True)
        top.scroll.items = [(40, 59), (99, 59)]  # reordered live retained subset in same strip
        self.model.sync(top, True)
        lo, hi = top.scroll.group()
        self.assertAlmostEqual((lo + hi) / 2, top.width / 2)
        self.assertAlmostEqual(self.model.last_delta, -10.5)
        self.model.sync(top, False)
        self.assertEqual(top.scroll.x, 51)

    def test_native_reset_rebases_and_returns_only_to_that_baseline(self):
        top = Top()
        self.model.sync(top, True)
        self.assertEqual(top.scroll.x, 108)
        top.scroll.x = 63  # native writer reset after prior centering
        self.model.sync(top, True)
        self.assertEqual(top.scroll.x, 108)  # 196.5 minus half the 177pt title span
        self.assertEqual(self.model.last_delta, 45)
        self.assertEqual(sum(top.scroll.group()) / 2, top.width / 2)
        self.model.sync(top, False)
        self.assertEqual(top.scroll.x, 63)

    def test_lost_write_ownership_never_restores_over_native_value(self):
        top = Top()
        self.model.sync(top, True)
        top.scroll.x = 77
        self.model.sync(top, False)
        self.assertEqual(top.scroll.x, 77)

    def test_repeated_sync_is_idempotent_and_return_is_idempotent(self):
        top = Top()
        self.model.sync(top, True)
        first_writes = self.model.writes
        for _ in range(5):
            self.model.sync(top, True)
        self.assertEqual(top.scroll.x, 108)
        self.assertEqual(self.model.writes, first_writes)
        self.model.sync(top, False)
        self.model.sync(top, False)
        self.assertEqual(top.scroll.x, 51)


if __name__ == "__main__":
    unittest.main()
