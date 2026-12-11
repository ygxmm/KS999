"""Source contracts + independent model ONLY; never executes UIKit/Objective-C.
RGBA fixtures describe successful canonical sRGB conversions, not a Python ICC
implementation. UIKit/CoreGraphics conversion and device behavior remain untested.
Usage: python3 -B Tests/check-featured-comment-color.py [root] [--v18-model]
"""
from dataclasses import dataclass
from pathlib import Path
import math
import sys
import unittest

ROOT = Path(sys.argv.pop(1)) if len(sys.argv) > 1 and not sys.argv[1].startswith('-') else Path(__file__).resolve().parents[1]
LEGACY = '--v18-model' in sys.argv
if LEGACY:
    sys.argv.remove('--v18-model')
S = (ROOT / 'Sources/KS999FeaturedCommentBackdrop.m').read_text()
EPS = 1e-6  # Absolute canonical-component tolerance, far below 1/255; alpha too.

@dataclass(frozen=True)
class Color:
    kind: str
    values: tuple = ()

RGB = Color('rgb', (0., 0., 0., 1.))
GRAY = Color('gray', (0., 1.))
IDLE = Color('rgb', (.12, .18, .22, 1.))
FOREIGN = Color('rgb', (.3, .4, .5, 1.))

def rgba(c, trait):
    if c is None:
        return None
    if c.kind == 'dynamic':
        return rgba(c.values[trait == 'dark'], trait)
    if c.kind == 'gray':
        v = (*c.values[:1] * 3, c.values[1])
    elif c.kind == 'rgb':
        v = c.values
    else:  # pattern / conversion failure are deliberately not comparable
        return None
    return v if len(v) == 4 and all(math.isfinite(x) for x in v) else None

def equal(a, b, trait='dark'):
    if LEGACY:
        return a == b  # Fixture models the observed v18 cross-class isEqual NO.
    x, y = rgba(a, trait), rgba(b, trait)
    return x is not None and y is not None and all(abs(i-j) <= EPS for i, j in zip(x, y))

class Lease:
    """Sequential authority model, not a port/execution of production UIKit."""
    def __init__(self):
        self.physical = ('page', 'parent', 'window')
        self.original = self.physical
        self.associated = True
        self.eligible = True
        self.busy = self.comment = self.zoom = False
        self.binding = 'A'
        self.capture_binding = None
        self.color = GRAY
        self.native = RGB
        self.idle = self.applied = None
        self.yielded = True
        self.owned = self.opened = False
        self.writes = self.restores = 0
        self.trait = 'dark'
        self.readback_ok = True
        self.record = True
    def physical_authority(self):
        return self.associated and self.physical == self.original and all(self.original)
    def eq(self, a, b):
        return equal(a, b, self.trait)
    def put(self, target, restoring=False):
        if not self.eq(target, target):
            return False
        if self.eq(self.color, target):
            return True
        if self.readback_ok:
            self.color = target
        if restoring:
            self.restores += 1
        else:
            self.writes += 1
        return self.eq(self.color, target)
    def owns(self):
        return self.owned and not self.yielded and self.physical_authority() and self.eq(self.color, self.applied)
    def restore(self):
        if self.owned and not self.owns():
            self.yielded = True
        if self.owns() and not self.put(self.native, restoring=True):
            self.yielded = True
        self.owned = False
        self.applied = None
    def retire(self):
        self.restore()
        self.opened = False
        self.idle = self.capture_binding = None
        if not self.yielded:
            self.record = False
    def preopen(self, idle=IDLE, requested=True):
        if not requested or not self.eligible:
            return
        empty_tombstone = self.yielded and not self.owned and self.capture_binding is None and not self.opened and self.idle is None and self.applied is None
        if self.capture_binding != self.binding:
            self.retire()  # Production pre-cleanup happens before restore/capture.
        self.restore()
        if self.zoom or self.opened or self.busy or self.comment or not self.eq(idle, idle):
            return
        if self.yielded:
            if LEGACY or not (empty_tombstone and self.physical_authority() and not self.owned and
                    self.capture_binding is None and self.idle is None and self.applied is None and
                    self.native is not None and self.eq(self.color, self.native)):
                return
            self.yielded = False
        if not self.eq(self.color, self.native):
            self.yielded = True
            return
        self.capture_binding = self.binding
        self.idle = idle
        self.opened = True
        self.zoom = True
    def close(self, after_binding=None):
        was = self.zoom
        self.zoom = False
        if after_binding is not None:
            self.binding = after_binding
        if not self.eligible or self.capture_binding != self.binding:
            self.retire()
            return
        if not was or not self.opened:
            return
        self.opened = False
        if not self.physical_authority() or self.yielded or not self.eq(self.color, self.native):
            self.yielded = True
            return
        if not self.put(self.idle):
            self.yielded = True; self.owned = False; self.applied = None
            return
        self.applied = self.color
        self.owned = self.eq(self.applied, self.idle)

class SourceContracts(unittest.TestCase):
    def test_color_uses_one_trait_and_known_rgba_space(self):
        helper = S.partition('static BOOL ks999_backdropColorEqual(')[2].partition('static BOOL ks999_backdropVisible(')[0]
        for token in ('UIView *page', 'page.traitCollection', 'kCGColorSpaceExtendedSRGB',
                      'ks999_backdropRGBA(a, traits, space', 'ks999_backdropRGBA(b, traits, space',
                      'fabs(', '1e-6', 'CGColorSpaceRelease(space)'):
            self.assertIn(token, helper)
        self.assertNotIn('isEqual:', helper)
        self.assertNotIn('a == b', helper)
        normalize = S.partition('static BOOL ks999_backdropRGBA(')[2].partition('static BOOL ks999_backdropColorEqual(')[0]
        for token in ('resolvedColorWithTraitCollection:traits', 'CGColorCreateCopyByMatchingToColorSpace',
                      'kCGColorSpaceModelPattern', 'CGColorGetNumberOfComponents(converted) == 4',
                      'CGColorSpaceGetModel', 'kCGColorSpaceModelRGB', 'isfinite',
                      'i < 4', 'CGColorRelease(converted)'):
            self.assertIn(token, normalize)
        self.assertIn('#import <math.h>', S)
        self.assertIn('#import <string.h>', S)
    def test_rearm_requires_full_physical_and_capture_authority(self):
        gate = S.partition('static BOOL ks999_backdropCurrentResource(')[2].partition('static void ks999_backdropRestore(')[0]
        for token in ('s.yielded', '!s.owned', '!s.binding', '!s.opened', '!s.idleColor', '!s.appliedColor',
                      's.page == before.page', 's.parent == before.parent', 's.window == before.window',
                      's.page.superview == s.parent', 's.page.window == s.window',
                      'objc_getAssociatedObject(s.page, &ks999_featuredBackdropKey) == s',
                      's.nativeColor', 'ks999_backdropColorEqual(s.page, s.page.backgroundColor, s.nativeColor)'):
            self.assertIn(token, gate)
        transition = S.partition('void ks999_runFeaturedCommentTransition(')[2]
        self.assertLess(transition.index('const BOOL emptyTombstone'), transition.index('ks999_backdropRetire(old)'))
        self.assertLess(transition.index('const BOOL emptyTombstone'), transition.index('ks999_backdropRetire(s)'))
        self.assertIn('s == entryState && emptyTombstone && ks999_backdropCanRearm(s, before)', transition)
        body = S.partition('BOOL wasZooming')[2].partition('if (nativeUpdate) nativeUpdate();')[0]
        self.assertLess(body.index('if (!wasZooming && !s.opened'), body.index('ks999_backdropCanRearm(s, before)'))
        self.assertLess(body.index('![before.detail updatingContentLayout]'), body.index('ks999_backdropCanRearm(s, before)'))
        self.assertLess(body.index('if (idle)'), body.index('ks999_backdropCanRearm(s, before)'))
        self.assertLess(body.index('ks999_backdropCanRearm(s, before)'), body.index('s.idleColor=idle'))
        self.assertIn('s.binding=before; s.yielded=NO;', body)
        self.assertIn('ks999_backdropColorEqual(before.page, idle, idle)', body)
        self.assertIn('ks999_backdropCurrentResource(s)', gate.partition('ks999_backdropCanRearm(')[2])
        apply = S.partition('static void ks999_backdropApply(')[2].partition('static void ks999_backdropFinishTransition(')[0]
        self.assertLess(apply.index('!ks999_backdropCurrentResource(s)'), apply.index('ks999_backdropPut('))
        put = S.partition('static BOOL ks999_backdropPut(')[2].partition('static BOOL ks999_backdropCurrentResource(')[0]
        self.assertLess(put.index('!ks999_backdropColorEqual(page, color, color)'), put.index('page.backgroundColor = color'))
    def test_put_receipt_failure_keeps_yielded_tombstone(self):
        self.assertIn('static BOOL ks999_backdropPut(', S)
        put = S.partition('static BOOL ks999_backdropPut(')[2].partition('static BOOL ks999_backdropCurrentResource(')[0]
        self.assertIn('return NO;', put)
        self.assertIn('return YES;', put)
        self.assertIn('return ks999_backdropColorEqual(page, page.backgroundColor, color);', put)
        restore = S.partition('static void ks999_backdropRestore(')[2].partition('static void ks999_backdropRetire(')[0]
        self.assertIn('!ks999_backdropPut(s.page, s.nativeColor)', restore)
        self.assertIn('s.yielded = YES;', restore)
        apply = S.partition('static void ks999_backdropApply(')[2].partition('static void ks999_backdropFinishTransition(')[0]
        self.assertIn('if (!ks999_backdropPut(s.page, s.idleColor))', apply)
        self.assertLess(apply.index('if (!ks999_backdropPut('), apply.index('s.appliedColor = s.page.backgroundColor'))
    def test_single_writer_and_no_new_async_or_hooks(self):
        import re
        self.assertEqual(len(re.findall(r'\bpage\.backgroundColor\s*=', S)), 1)
        self.assertNotRegex(S, r'dispatch_after|dispatch_async|NSTimer|CADisplayLink|%hook')

class Colors(unittest.TestCase):
    def test_gray_rgb_black_both_directions(self):
        self.assertTrue(equal(GRAY, RGB)); self.assertTrue(equal(RGB, GRAY))
    def test_alpha_mismatch(self):
        self.assertFalse(equal(GRAY, Color('rgb', (0., 0., 0., .5))))
    def test_foreign_distinct(self):
        self.assertFalse(equal(GRAY, FOREIGN))
    def test_dynamic_same_trait(self):
        d = Color('dynamic', (FOREIGN, RGB))
        self.assertTrue(equal(d, GRAY, 'dark')); self.assertFalse(equal(d, GRAY, 'light'))
    def test_fail_closed_even_same_object(self):
        for color in (None, Color('pattern'), Color('fail'), Color('rgb', (float('nan'), 0., 0., 1.)), Color('rgb', (float('inf'), 0., 0., 1.))):
            with self.subTest(color=color):
                self.assertFalse(equal(color, color)); self.assertFalse(equal(color, RGB))
    def test_strict_float_threshold_all_components(self):
        for i in range(4):
            near = list(RGB.values); near[i] += EPS / 2
            far = list(RGB.values); far[i] += 1 / 255
            self.assertTrue(equal(RGB, Color('rgb', tuple(near))))
            self.assertFalse(equal(RGB, Color('rgb', tuple(far))))

class Authority(unittest.TestCase):
    def test_trusted_tombstone_recaptures_new_idle_only(self):
        m = Lease(); m.preopen(); self.assertEqual(m.writes, 0); m.close()
        self.assertEqual((m.color, m.writes, m.owned), (IDLE, 1, True))
    def test_owned_semantic_applied_restores(self):
        m = Lease(); m.yielded = False; m.owned = True; m.applied = RGB
        m.native = FOREIGN; m.color = GRAY; m.restore()
        self.assertEqual((m.color, m.restores, m.yielded), (FOREIGN, 1, False))
    def test_false_without_capture_cannot_rearm_or_write(self):
        m = Lease(); m.zoom = True; m.preopen(requested=False); m.close()
        self.assertEqual((m.writes, m.restores, m.yielded, m.idle), (0, 0, True, None))
    def test_foreign_never_recaptured(self):
        m = Lease(); m.color = FOREIGN; m.preopen(); m.close(); m.preopen(); m.close()
        self.assertEqual((m.color, m.writes, m.restores, m.yielded), (FOREIGN, 0, 0, True))
    def test_no_native_baseline_or_invalid_colors(self):
        for baseline, current in ((None, GRAY), (RGB, Color('pattern')), (RGB, Color('fail')), (RGB, Color('rgb', (0., 0., 0., .5)))):
            m = Lease(); m.native = baseline; m.color = current; m.preopen(); m.close()
            self.assertEqual((m.writes, m.restores), (0, 0))
    def test_page_parent_window_and_current_association_required(self):
        for p in (('other', 'parent', 'window'), ('page', 'other', 'window'), ('page', 'parent', 'other')):
            m = Lease(); m.physical = p; m.preopen(); m.close(); self.assertEqual(m.writes, 0)
        m = Lease(); m.associated = False; m.preopen(); m.close(); self.assertEqual(m.writes, 0)
    def test_ineligible_or_busy_or_comment_or_already_zooming(self):
        for key, value in (('eligible', False), ('busy', True), ('comment', True), ('zoom', True)):
            m = Lease(); setattr(m, key, value); m.preopen(); m.close(); self.assertEqual(m.writes, 0)
    def test_old_capture_cannot_rearm_tombstone(self):
        for key, value in (('idle', FOREIGN), ('capture_binding', 'old'), ('opened', True), ('applied', RGB), ('owned', True)):
            m = Lease(); setattr(m, key, value); m.preopen(); self.assertTrue(m.yielded); self.assertEqual(m.writes, 0)
    def test_changed_binding_cannot_apply_old_idle(self):
        m = Lease(); m.preopen(); m.close(after_binding='B')
        self.assertEqual((m.writes, m.idle, m.capture_binding, m.opened), (0, None, None, False))
    def test_current_new_binding_captures_fresh_not_old(self):
        m = Lease(); m.binding = 'B'; new = Color('rgb', (.7, .1, .2, 1.)); m.preopen(new); m.close()
        self.assertEqual((m.color, m.writes, m.capture_binding), (new, 1, 'B'))
    def test_lost_association_or_parent_after_capture_cannot_close_write(self):
        for key, value in (('associated', False), ('physical', ('page','new','window')), ('physical', ('page','parent','new'))):
            m = Lease(); m.preopen(); setattr(m, key, value); m.close()
            self.assertEqual((m.writes, m.restores, m.yielded), (0, 0, True))
    def test_pattern_or_failed_idle_never_captured_or_written(self):
        for idle in (Color('pattern'), Color('fail')):
            m = Lease(); m.preopen(idle); m.close()
            self.assertEqual((m.writes, m.idle, m.yielded), (0, None, True))
    def test_precleanup_cannot_rearm_old_binding_capture_in_same_call(self):
        m = Lease(); m.capture_binding = 'old'; m.idle = FOREIGN; m.opened = True
        m.preopen(); m.close()
        self.assertEqual((m.writes, m.idle, m.capture_binding, m.yielded), (0, None, None, True))
        m.preopen(); m.close()
        self.assertEqual((m.writes, m.color), (1, IDLE))
    def test_owned_foreign_or_reparent_or_assoc_yields_no_restore(self):
        for mutate in (lambda m: setattr(m, 'color', FOREIGN), lambda m: setattr(m, 'physical', ('page','new','window')), lambda m: setattr(m, 'associated', False)):
            m = Lease(); m.owned = True; m.yielded = False; m.applied = m.color
            mutate(m); before = m.color; m.restore()
            self.assertEqual((m.color, m.restores, m.yielded), (before, 0, True))

    def test_dynamic_native_becomes_invalid_retire_keeps_tombstone(self):
        for bad in (Color('pattern'), Color('fail')):
            m = Lease()
            m.native = Color('dynamic', (bad, RGB))
            m.preopen()
            m.close()
            self.assertTrue(m.owned)
            m.trait = 'light'
            m.retire()
            self.assertEqual(
                (m.color, m.restores, m.record, m.yielded, m.owned),
                (IDLE, 0, True, True, False))
            m.preopen()
            m.close()
            self.assertEqual(
                (m.color, m.writes, m.native),
                (IDLE, 1, Color('dynamic', (bad, RGB))))
    def test_write_readback_failure_cannot_claim_owned(self):
        m = Lease()
        m.preopen()
        m.readback_ok = False
        m.close()
        self.assertEqual(
            (m.owned, m.yielded, m.applied),
            (False, True, None))

if __name__ == '__main__':
    unittest.main(verbosity=2)
