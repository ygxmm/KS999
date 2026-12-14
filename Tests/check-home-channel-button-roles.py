#!/usr/bin/env python3
"""Independent row replay + static wiring checks. No Objective-C or device execution.
Run: python3 -B Tests/check-home-channel-button-roles.py -q
"""
from dataclasses import dataclass, replace
from pathlib import Path
import re
import unittest


NAV = 'KSCubeTopBarNavigationButton'
SEARCH = 'KSSearchEntryBaseButton'
TOP = object()


@dataclass(frozen=True, eq=False)  # Alias checks use object identity.
class Button:
    kind: str
    x: int
    y: int = 61
    size: tuple = (40, 40)
    hidden: bool = False
    alpha: float = 1
    effective: tuple = (False, 1)
    owner: object = TOP

    def stamp(self):
        # Integral screen coordinates in this fixture. Equivalent replacements are OK.
        return self.kind, self.x, self.y, self.size, self.hidden, self.alpha, self.effective


MENU, FIND, EDIT = Button(NAV, 11), Button(SEARCH, 342), Button(NAV, 294)
FULL, SHORT = (12, 2, 3, 4, 55), (2, 3, 4)
TITLES = tuple(object() for _ in FULL)


@dataclass(frozen=True)
class Row:
    pages: tuple
    indices: tuple
    items: tuple
    right: tuple
    left: tuple = (MENU,)
    edit: Button = EDIT
    selected: int = 3


# Hand-transcribed anonymous UI fields, trace rows 2, 5 and 8. Row 8 was the
# v38 rollback. Reuse its layout as the expected result of an explicit unhide.
BEFORE = Row(FULL, (2, 2, 2), TITLES, (FIND,))
AFTER = Row(SHORT, (1, 1, 1), TITLES[1:4], (FIND, EDIT))
RESTORED = Row(FULL, (2, 2, 2), (object(), *TITLES[1:4], object()), (FIND,))


def protected_right(row):
    edit = row.edit
    if edit in row.left or edit in row.items or row.right.count(edit) > 1:
        return None
    if edit not in row.right:
        return row.right
    peers = tuple(b for b in row.right if b is not edit)
    if edit.kind != NAV or edit.owner is not TOP:
        return None
    if (any(b.owner is not TOP for b in peers) or
            sum(b.kind == SEARCH for b in peers) != 1):
        return None
    return peers


def snapshot(row):
    i = row.indices[0]
    if (row.indices != (i, i, i) or not 0 <= i < len(row.pages) or
            row.pages[i] != row.selected or len(row.items) != len(row.pages)):
        return None
    right = protected_right(row)
    if right is None:
        return None
    seen = set(row.items)
    for button in row.left + right:
        if button in seen or button.owner is not TOP:
            return None
        seen.add(button)
    return tuple(tuple(b.stamp() for b in side) for side in (row.left, right))


def accepts(before, after, target=SHORT):
    baseline = snapshot(before)
    return (baseline is not None and after.pages == target and
            before.selected == after.selected and snapshot(after) == baseline)


class Migration(unittest.TestCase):
    def test_native_order_and_reverse_with_sort_visible_or_hidden(self):
        self.assertEqual(tuple(p for p in FULL if p not in {12, 55}), SHORT)
        for hidden in (False, True):
            with self.subTest(sort_hidden=hidden):
                edit = replace(EDIT, hidden=True, effective=(True, 1)) if hidden else EDIT
                full = replace(BEFORE, edit=edit)
                short = replace(AFTER, edit=edit, right=(FIND, edit))
                self.assertIs(protected_right(full), full.right)
                self.assertEqual(protected_right(short), (FIND,))
                self.assertTrue(accepts(full, short))
                self.assertTrue(accepts(short, replace(RESTORED, edit=edit), FULL))
                self.assertEqual(short.right, (FIND, edit))

    def test_only_current_edit_is_exempt_at_any_position(self):
        other = Button(NAV, 246)
        before = replace(BEFORE, right=(FIND, other))
        for right in ((EDIT, FIND, other), (FIND, EDIT, other), (FIND, other, EDIT)):
            self.assertTrue(accepts(before, replace(AFTER, right=right)))
        for right in ((other, FIND, EDIT), (FIND, EDIT), (FIND, EDIT, replace(other, x=245))):
            self.assertFalse(accepts(before, replace(AFTER, right=right)))
        impostor = replace(EDIT)
        fake = replace(AFTER, right=(FIND, impostor))
        self.assertIs(protected_right(fake), fake.right)
        self.assertFalse(accepts(BEFORE, fake))

    def test_real_buttons_stay_protected_by_semantics(self):
        equivalent = replace(AFTER, left=(replace(MENU),), right=(replace(FIND), EDIT))
        self.assertTrue(accepts(BEFORE, equivalent))
        for change in (dict(x=20), dict(y=160), dict(size=(39, 40)), dict(hidden=True), dict(alpha=.5),
                       dict(effective=(True, 1)), dict(effective=(False, .5)), dict(kind='Other')):
            with self.subTest(change=change):
                self.assertFalse(accepts(BEFORE, replace(AFTER, left=(replace(MENU, **change),))))
                self.assertFalse(accepts(BEFORE, replace(AFTER, right=(replace(FIND, **change), EDIT))))

    def test_alias_or_unproven_edit_role_fails_even_before_comparison(self):
        for bad in (replace(AFTER, left=(EDIT,)), replace(AFTER, items=(EDIT, *TITLES[2:4])),
                    replace(AFTER, right=(EDIT, FIND, EDIT)), replace(AFTER, right=(EDIT,)),
                    replace(AFTER, left=(FIND,), right=(EDIT,)),
                    replace(AFTER, right=(replace(FIND, owner=object()), EDIT)),
                    replace(AFTER, right=(replace(FIND), FIND, EDIT))):
            self.assertIsNone(protected_right(bad))
        for fake in (replace(EDIT, kind=SEARCH), replace(EDIT, kind='Other'), replace(EDIT, owner=object())):
            self.assertIsNone(protected_right(replace(AFTER, edit=fake, right=(FIND, fake))))

    def test_duplicates_wrong_order_and_selection_drift(self):
        for bad in (replace(AFTER, right=(FIND, FIND, EDIT)), replace(AFTER, left=(FIND,)),
                    replace(AFTER, items=(FIND, *TITLES[2:4])), replace(AFTER, pages=(4, 3, 2)),
                    replace(AFTER, indices=(1, 2, 1)), replace(AFTER, indices=(2, 2, 2)),
                    replace(AFTER, indices=(0, 0, 0), selected=2)):
            self.assertFalse(accepts(BEFORE, bad))


def source(name):
    path = Path(__file__).resolve().parents[1] / 'Sources' / ('KS999HomeChannel' + name)
    return re.sub(r'//[^\n]*|/\*.*?\*/', '', path.read_text(), flags=re.S) if path.exists() else ''


class SourceContract(unittest.TestCase):
    def test_shared_role_entry(self):
        header = source('Buttons.h')
        for token in ('ks999_homeChannelProtectedRight(', NAV, SEARCH, 'indexOfObjectIdenticalTo:edit',
                      'peer == edit', 'searchCount != 1', 'isDescendantOfView:top',
                      'for (id value in left) if (value == edit)',
                      'for (id value in items) if (value == edit)',
                      '[right mutableCopy]', '[peers removeObjectAtIndex:slot]'):
            self.assertIn(token, header)
        self.assertNotRegex(header, r'\b(?:setHidden|setFrame|setChildrenConfig):|\[right remove')

    def test_two_callers_share_one_rule(self):
        for name in ('Runtime.m', 'Sort.m'):
            with self.subTest(name=name):
                code = source(name)
                self.assertEqual(code.count('ks999_homeChannelProtectedRight('), 1)
                for role in ('leftButtons', 'rightButtons', 'editBtn', 'viewItems'):
                    self.assertIn('@"' + role + '"', code)
                self.assertNotIn('HCSUnaliased(', code)
                self.assertNotIn('|| value == edit ||', code)
                self.assertNotIn('searchButtonView', code)

    def test_still_protect_actual_button_geometry_and_selection(self):
        runtime = ' '.join(source('Runtime.m').split())
        for token in ('RButtons(top, rawLeft, items, seen)', 'RButtons(top, peers, items, seen)',
                      'toCoordinateSpace:', 'effectiveHidden', 'effectiveAlpha',
                      'selectedIndex', 'cubePageId', 'selected == previous',
                      'RButtonMatch(before[@"right"], after[@"right"])'):
            self.assertIn(token, runtime)


if __name__ == '__main__':
    unittest.main()
