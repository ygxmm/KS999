#!/usr/bin/env python3
"""Source contracts + independent policy model. NOT a native runtime/UI test."""
from pathlib import Path
import math
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
SRC = (ROOT / 'Sources/KS999PublishTime.m').read_text()
HDR = (ROOT / 'Sources/KS999PublishTime.h').read_text()


def body(name):
    start = SRC.index(name + '(')
    start = SRC.index('{', start)
    level = 1
    end = start + 1
    while level:
        if SRC[end] == '{':
            level += 1
        elif SRC[end] == '}':
            level -= 1
        end += 1
    return SRC[start:end]


def without_owned(values, owned):
    return [value for value in values if value not in owned]


def retire(current, original, installed, same, owned, restore=True):
    if restore and same and current == installed:
        return original[:]
    return without_owned(current, owned)


def plan(native, caption, row, relative):
    if native.count(caption) != 1:
        return None
    result = []
    for element in native:
        if element not in relative:
            result.append(element)
        if element == caption:
            result.append(row)
    return result


def valid_timestamp(value, now):
    return (isinstance(value, (int, float)) and not isinstance(value, bool)
            and math.isfinite(value) and 946684800000 <= value <= now + 86400000)


class SourceContracts(unittest.TestCase):
    def test_normal_objc_and_parent_installer(self):
        for token in ('%hook', '%orig', '%group', '%ctor', '__attribute__((constructor'):
            self.assertNotIn(token, SRC)
        self.assertIn('#import <substrate.h>', SRC)
        self.assertIn('BOOL ks999_installPublishTimeHooks(void)', SRC)
        self.assertIn('BOOL ks999_installPublishTimeHooks(void)', HDR)
        self.assertEqual(SRC.count('MSHookMessageEx('), 5)
        self.assertIn('if (!NSThread.isMainThread) return NO;', body('ks999_installPublishTimeHooks'))
        self.assertIn('if (installed) return YES;', body('ks999_installPublishTimeHooks'))

    def test_only_proven_hooks_once_original(self):
        pairs = [('ks999_ptSetElements', 'ks999_ptOrigSetElements', 'setElements:'),
                 ('ks999_ptSetItem', 'ks999_ptOrigSetItem', 'setGrootViewItem:'),
                 ('ks999_ptWillOn', 'ks999_ptOrigWillOn', 'changeStateToWillOnTableView'),
                 ('ks999_ptDidOn', 'ks999_ptOrigDidOn', 'changeStateToDidOnTableView'),
                 ('ks999_ptDidOut', 'ks999_ptOrigDidOut', 'changeStateToDidOutTableView')]
        for hook, orig, selector in pairs:
            self.assertEqual(len(re.findall(r'\b' + orig + r'\(', body(hook))), 1)
            self.assertIn('@"' + selector + '"', SRC)
            self.assertIn('@finally', body(hook))
        installer = body('ks999_installPublishTimeHooks')
        for expr in ['group, set, "v24@0:8@16"', 'cell, bind, "v24@0:8@16"',
                     'cell, will, "v16@0:8"', 'cell, did, "v16@0:8"', 'cell, out, "v16@0:8"']:
            self.assertIn(expr, installer)
        self.assertIn('strcmp(actual, encoding) == 0', SRC)

    def test_no_geometry_or_region_or_async_binder(self):
        for token in ('setItems:', 'setFrame:', '.frame =', '.bounds =', 'layoutSubviews',
                      'layoutWithParentSize:', 'bindWithModel', 'dispatch_after', 'NSTimer',
                      'CADisplayLink', '@"poi"', '@"region"', '@"captionIpLocation"'):
            self.assertNotIn(token, SRC)
        self.assertNotRegex(SRC, r'MSHookMessageEx\([^,]*(?:UIView|UILabel)')
        self.assertEqual(body('ks999_ptWrite').count('objc_msgSend'), 2)
        self.assertIn('ks999_ptOrder(ks999_ptElements(group), elements)', body('ks999_ptWrite'))

    def test_time_source_is_guarded_object_milliseconds(self):
        binding = body('ks999_ptBinding')
        self.assertIn('ks999_ptGet(feed, NSSelectorFromString(@"timestamp"))', binding)
        self.assertIn('isKindOfClass:NSNumber.class', binding)
        self.assertIn('CFBooleanGetTypeID', binding)
        self.assertIn('isfinite(ms)', binding)
        self.assertIn('"@16@0:8"', body('ks999_ptGet'))
        formatter = body('ks999_ptText')
        for token in ('yyyy.MM.dd HH:mm', 'NSTimeZone.localTimeZone', 'NSCalendarIdentifierGregorian',
                      'en_US_POSIX', 'milliseconds / 1000.0', '946684800000.0', '86400000.0'):
            self.assertIn(token, formatter)
        self.assertIn('not server-verified publication semantics', formatter)

    def test_native_row_and_default_off(self):
        new_row = body('ks999_ptNewRow')
        for token in ('[[ks999_ptElementClass alloc] init]', 'setupUIViews', 'label.text = text',
                      'label.numberOfLines = 1', 'view.userInteractionEnabled = NO',
                      '((UIView *)icon).hidden = YES', 'ks999_publishTimeColor()'):
            self.assertIn(token, new_row)
        apply = body('ks999_ptApply')
        self.assertIn('if (!ks999_isPublishTimeEnabled()) { if (old)', apply)
        self.assertLess(apply.index('if (!ks999_isPublishTimeEnabled())'), apply.index('ks999_ptNewRow(text)'))
        self.assertIn('if (!captionView || captionView.superview != group', apply)
        self.assertIn('if (element == caption) [planned addObject:row]', apply)
        self.assertIn('input.count == 0 || input.count >= 40', apply)

    def test_ownership_and_external_input_win(self):
        cleanup = body('ks999_ptRetire')
        self.assertIn('restoreInput && same && ks999_ptOrder(current, state.installed)', cleanup)
        self.assertIn('ks999_ptWrite(group, state.original)', cleanup)
        self.assertIn('ks999_ptWithoutOwned(current)', cleanup)
        self.assertIn('[ks999_ptGroups removeObject:group]', cleanup)
        self.assertIn('view.superview == group', cleanup)
        hook = body('ks999_ptSetElements')
        self.assertIn('forwarded = ks999_ptWithoutOwned(input)', hook)
        self.assertIn('ks999_ptRetire(receiver, NO, NO)', hook)
        self.assertIn('objc_getAssociatedObject(element, &ks999_ptOwnedKey)', body('ks999_ptOwned'))
        self.assertNotIn('NSValue valueWithPointer', SRC)
        self.assertIn('a.milliseconds == b.milliseconds', body('ks999_ptSame'))

    def test_refresh_discovers_only_relevant_scene_windows(self):
        refresh = body('ks999_ptRefresh')
        self.assertIn('UIApplication.sharedApplication.connectedScenes', refresh)
        self.assertIn('isKindOfClass:UIWindowScene.class', refresh)
        self.assertIn('UISceneActivationStateForegroundActive', refresh)
        self.assertIn('UISceneActivationStateForegroundInactive', refresh)
        self.assertIn('((UIWindowScene *)scene).windows', refresh)
        self.assertIn('window.isKeyWindow && !window.hidden', refresh)
        self.assertNotIn('UIApplication.sharedApplication.windows', refresh)
        self.assertIn('sceneCount > 16', refresh)
        self.assertIn('count > 16', refresh)
        self.assertNotIn('Wno-deprecated', SRC)

    def test_visibility_and_color_notification(self):
        self.assertIn('ks999_ptRelative(label.text)', body('ks999_ptSuppress'))
        restore = body('ks999_ptRestoreHidden')
        for token in ('if (same)', 'v.superview == lease.parent', 'lease.requiresAnchor',
                      'anchor.superview == lease.anchorParent', 'v.hidden = NO'):
            self.assertIn(token, restore)
        self.assertIn('existing.requiresAnchor = (view == label)', body('ks999_ptSuppress'))
        self.assertIn('KS999PublishTimePreferencesDidChangeNotification', SRC)
        self.assertIn('queue:NSOperationQueue.mainQueue', SRC)
        self.assertIn('ks999_ptLabel(old.row).textColor = color', body('ks999_ptApply'))
        self.assertNotIn('UIColor.whiteColor', SRC)
        self.assertIn('ks999_ptDepth >= 8', SRC)
        self.assertIn('budget.count >= 8', SRC)
        self.assertIn('visits++ < 900', SRC)
        self.assertIn('depth >= 22', SRC)
        self.assertNotIn('ks999_ptScan', body('ks999_ptDidOut'))


class IndependentPolicyModel(unittest.TestCase):
    def test_missing_native_time_still_inserts_once(self):
        self.assertEqual(plan(['author', 'caption', 'music'], 'caption', 'owned', set()),
                         ['author', 'caption', 'owned', 'music'])
        self.assertEqual(plan(['caption'], 'caption', 'owned', set()), ['caption', 'owned'])

    def test_relative_native_row_is_replaced_only(self):
        self.assertEqual(plan(['author', 'caption', 'relative', 'badge'], 'caption', 'owned', {'relative'}),
                         ['author', 'caption', 'owned', 'badge'])
        self.assertIsNone(plan(['caption', 'caption'], 'caption', 'owned', set()))

    def test_restore_only_same_binding_exact_order(self):
        original, installed = ['author', 'caption', 'relative'], ['author', 'caption', 'owned']
        self.assertEqual(retire(installed, original, installed, True, {'owned'}), original)
        for foreign in (['new', 'owned', 'caption'], ['owned', 'new'], ['new']):
            self.assertEqual(retire(foreign, original, installed, True, {'owned'}),
                             without_owned(foreign, {'owned'}))
        self.assertEqual(retire(installed, original, installed, False, {'owned'}), ['author', 'caption'])
        self.assertEqual(retire(installed, original, installed, True, {'owned'}, restore=False), ['author', 'caption'])

    def test_timestamp_no_now_fallback(self):
        now = 1797060000000
        for bad in (None, True, '1797060000000', math.nan, math.inf, -1, 0,
                    1797060000, 946684799999, now + 86400001):
            self.assertFalse(valid_timestamp(bad, now), repr(bad))
        for good in (946684800000, 1796992567005, now, now + 86400000):
            self.assertTrue(valid_timestamp(good, now))

    def test_visibility_text_replacement_and_disabled_sequences(self):
        suppress = body('ks999_ptSuppress')
        self.assertLess(suppress.index('ks999_ptRestoreHidden(state, YES)'),
                        suppress.index('if (!label || !ks999_ptRelative(label.text))'))
        self.assertNotIn('isEqualToString', body('ks999_ptRestoreHidden'))
        # Independent physical-lease model; prehidden foreign views never leased.
        class LeaseModel:
            def __init__(self):
                self.hidden = {'old': False, 'new': False, 'split': False}
                self.leases = set()
                self.writes = 0
            def release(self, same=True):
                if same:
                    for view in self.leases:
                        if self.hidden[view]:
                            self.hidden[view] = False
                            self.writes += 1
                self.leases.clear()
            def refresh(self, label, is_time, enabled=True):
                if not enabled and not self.leases:
                    return
                self.release()
                if enabled and is_time:
                    for view in (label, 'split'):
                        if not self.hidden[view]:
                            self.leases.add(view)
                            self.hidden[view] = True
                            self.writes += 1
        for next_label, next_is_time in [('old', True), ('old', False), ('new', True)]:
            model = LeaseModel()
            model.refresh('old', True)  # 3天前
            model.refresh(next_label, next_is_time)  # 4天前 / non-time / replacement
            if next_label == 'new' or not next_is_time:
                self.assertFalse(model.hidden['old'])
            model.release()  # close
            self.assertFalse(any(model.hidden.values()))
            self.assertFalse(model.leases)
        model = LeaseModel()
        model.refresh('old', True, enabled=False)
        self.assertEqual(model.writes, 0)
        model.hidden['old'] = True
        model.refresh('old', True)
        model.release()
        self.assertTrue(model.hidden['old'])  # foreign prehidden not ours
        model = LeaseModel()
        model.refresh('old', True)
        model.release(same=False)
        self.assertTrue(model.hidden['old'])  # no replay across binding

    def test_visibility_lease_uses_physical_view_not_split_anchor(self):
        # Independent policy/weak-reference model, not Objective-C execution.
        # Mirrors requiresAnchor: label leases need their original label,
        # split leases do not, but every lease still needs its own parent.
        import gc
        import weakref

        class View:
            def __init__(self, parent):
                self.parent = parent
                self.hidden = False

        def capture(view, anchor, requires_anchor):
            if view.hidden:
                return None  # Foreign prehidden: never our lease.
            lease = (weakref.ref(view), view.parent, weakref.ref(anchor),
                     anchor.parent, requires_anchor)
            view.hidden = True
            return lease

        def restore(lease, same=True):
            if lease is None or not same:
                return False
            view_ref, parent, anchor_ref, anchor_parent, requires = lease
            view, anchor = view_ref(), anchor_ref()
            anchor_ok = not requires or (anchor is not None and anchor.parent is anchor_parent)
            if (view is not None and parent is not None and view.parent is parent
                    and anchor_ok and view.hidden):
                view.hidden = False
                return True
            return False

        parent = object()
        old_label, split = View(parent), View(parent)
        label_lease = capture(old_label, old_label, True)
        split_lease = capture(split, old_label, False)
        old_ref = weakref.ref(old_label)
        old_label.parent = None  # Remove the old label before replacement.
        self.assertFalse(restore(label_lease))  # Never touch detached old view.
        del old_label
        gc.collect()
        self.assertIsNone(old_ref())
        new_label = View(parent)
        # The old anchor is gone: the pre-fix condition would strand the split.
        self.assertIsNone(split_lease[2]())
        self.assertTrue(restore(split_lease))
        self.assertFalse(split.hidden)
        self.assertFalse(new_label.hidden)
        # Reacquire for the new label and close: both are restored.
        new_leases = [capture(new_label, new_label, True), capture(split, new_label, False)]
        self.assertTrue(all(restore(lease) for lease in new_leases))
        self.assertFalse(new_label.hidden or split.hidden)

        for scenario in ('new-binding', 'reparented', 'foreign-prehidden', 'replacement'):
            view, anchor = View(parent), View(parent)
            if scenario == 'foreign-prehidden':
                view.hidden = True
            lease = capture(view, anchor, False)
            if scenario == 'reparented':
                view.parent = object()
            replacement = View(parent)
            if scenario == 'replacement':
                del view
                gc.collect()
            restored = restore(lease, same=scenario != 'new-binding')
            self.assertFalse(restored, scenario)
            self.assertFalse(replacement.hidden, scenario)

    def test_native_time_pattern_matches_complete_dates_not_numeric_badges(self):
        literal = re.search(r'@"(\^\(\?:\[0-9\].*?)"\n\s+options:', SRC).group(1)
        pattern = re.compile(literal.replace('\\\\', '\\'))
        for text in ('3天前', '10分钟前', '1个月前', '刚刚', '昨天', '今天 12:30',
                     '2026.12.12 12:30', '2026-12-12', '2026/12/12 09:08',
                     '2026年12月12日', '12-12', '12月12日 12:30'):
            self.assertIsNotNone(pattern.fullmatch(text), text)
        for text in ('北京', '2026年12月', '3天前 · 北京', '3天前粉丝', '', '999',
                     '2026.12.12 12:30 认证', '2026.12.12粉丝', '12-12作品',
                     '2026.12.12 99:30', '2026-13-12', '1234次播放'):
            self.assertIsNone(pattern.fullmatch(text), text)

    def test_optional_icon_and_nested_group_discovery(self):
        new_row = body('ks999_ptNewRow')
        self.assertIn('(icon && ![icon isKindOfClass:UIView.class])', new_row)
        self.assertIn('if (icon) ((UIView *)icon).hidden = YES;', new_row)
        scan = body('ks999_ptScan')
        self.assertIn('if ([view isKindOfClass:ks999_ptGroupClass]) ks999_ptApply(view);', scan)
        self.assertNotIn('ks999_ptApply(view); continue;', scan)
        self.assertIn('NSArray *children = view.subviews;', scan)
        # Independent traversal model: an outer non-caption linear group cannot
        # prune the nested metadata group from lifecycle discovery.
        nodes = {'cell': ['outer'], 'outer': ['metadata'], 'metadata': ['label'], 'label': []}
        stack, visited = ['cell'], []
        while stack:
            node = stack.pop()
            visited.append(node)
            stack.extend(nodes[node])
        self.assertIn('metadata', visited)


if __name__ == '__main__':
    unittest.main(verbosity=2)
