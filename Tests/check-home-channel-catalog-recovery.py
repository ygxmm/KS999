#!/usr/bin/env python3
"""Independent event model + Objective-C source contracts, NOT a device test.

Run: python3 -B Tests/check-home-channel-catalog-recovery.py [--source Runtime.m]
Default source: candidate/Sources/KS999HomeChannelRuntime.m. --model-only runs
only the independent model. --source permits read-only v33 red verification.
No network, build, device, subprocess, or test-output files are used.
"""
import argparse
from dataclasses import dataclass
from pathlib import Path
import pickle
import re
import sys
import unittest


@dataclass(eq=False)
class Child:
    page: int
    parent: object
    sub: str = ""


@dataclass(eq=False)
class Item:
    page: int


def same(a, b):
    return len(a) == len(b) and all(x is y for x, y in zip(a, b))


class Events:
    """Identity/stamp/selection model; no Objective-C implementation execution."""
    def __init__(self):
        self.owner, self.config, self.root, self.top = (object() for _ in range(4))
        self.bound = (self.owner, self.config, self.root, self.top)
        self.full = tuple(Child(n, self.config) for n in (12, 2, 3, 4, 55))
        self.stamps = self.stamp(self.full)
        self.applied = self.current = self.full
        self.indices = [1, 1, 1]  # box / top / config: device fixture selects page 2
        self.selected = 2
        self.items = [Item(c.page) for c in self.current]
        self.selected_parent_ok = True
        self.retired = self.lost = self.protection_failed = False
        self.processing = False
        self.own_depth = self.update_depth = self.native_depth = self.global_depth = 0
        self.idle = True
        self.pending = True
        self.revision = 1
        self.writes = 0
        self.hidden = set()

    @staticmethod
    def stamp(children):
        return tuple((c.page, c.sub) for c in children)

    def binding(self):
        return not self.retired and all(x is y for x, y in zip(
            (self.owner, self.config, self.root, self.top), self.bound))

    def lease(self):
        return not self.lost and self.binding()

    def full_valid(self):
        return (1 <= len(self.full) <= 32
                and len({id(c) for c in self.full}) == len(self.full)
                and len({c.page for c in self.full}) == len(self.full)
                and self.stamp(self.full) == self.stamps
                and all(c.parent is self.config for c in self.full))

    def busy(self):
        return any((self.processing, self.own_depth, self.update_depth,
                    self.native_depth, self.global_depth))

    def matches(self, children):
        i, j, k = self.indices
        return (same(children, self.current)
                and len(children) == len(self.items)
                and len({id(v) for v in self.items}) == len(self.items)
                and len({c.page for c in children}) == len(children)
                and all(c.parent is self.config for c in children)
                and 0 <= i < len(children) and i == j == k
                and self.selected_parent_ok and children[i].page == self.selected
                and all(c.page == v.page for c, v in zip(children, self.items)))

    def lose(self):
        self.lost, self.pending = True, False
        self.revision += 1

    def settle(self):
        """Native catches up the three indices and ordered top-bar items."""
        i = next(i for i, c in enumerate(self.current) if c.page == self.selected)
        self.indices = [i, i, i]
        self.items = [Item(c.page) for c in self.current]

    def refresh(self):
        if self.lost or self.protection_failed:
            return
        if self.busy():
            self.pending = True
            return
        if not self.lease() or not self.full_valid():
            self.lose()
            return
        if not same(self.current, self.applied) and not same(self.current, self.full):
            self.lose()
            return
        if not self.idle or not self.matches(self.current):
            self.pending = True  # structural lag is NOT a revoked write lease
            return
        plan = tuple(c for c in self.full if c.page not in self.hidden)
        self.pending = False
        if same(plan, self.current):
            self.applied = self.current
            return
        # Tests hide page 4, never the selected page 2; no policy is redefined.
        assert any(c.page == self.selected for c in plan)
        self.revision += 1
        self.writes += 1
        self.applied = self.current = plan
        self.settle()

    def catalog(self):
        if (self.busy() or self.protection_failed or not self.binding()
                or not self.full_valid() or not same(self.current, self.applied)
                or not self.matches(self.current)):
            return ()
        if self.lost and not same(self.full, self.applied):
            return ()
        return tuple(c.page for c in self.full)


class RecoveryEvents(unittest.TestCase):
    def test_device_five_channels_transient_then_filter4_and_redisplay(self):
        m = Events()
        self.assertEqual(m.catalog(), (12, 2, 3, 4, 55))
        self.assertEqual(m.indices, [1, 1, 1])
        m.hidden = {4}
        m.indices[1] = 2
        m.refresh()
        self.assertTrue(m.pending)
        self.assertFalse(m.lost)
        self.assertEqual(m.writes, 0)
        self.assertEqual(m.catalog(), ())
        m.settle()
        m.refresh()
        self.assertEqual(tuple(c.page for c in m.current), (12, 2, 3, 55))
        self.assertEqual(m.catalog(), (12, 2, 3, 4, 55))
        self.assertEqual(m.selected, 2)
        self.assertEqual(m.indices, [1, 1, 1])
        m.hidden.clear()
        m.refresh()
        self.assertTrue(same(m.current, m.full))
        self.assertEqual(m.writes, 2)
        m.refresh()
        self.assertEqual(m.writes, 2)  # stable replay is idempotent

    def test_items_lag_remains_pending_then_catches_latest_preferences(self):
        m = Events()
        m.items.pop()
        m.hidden = {4}
        for _ in range(3):
            m.refresh()
            self.assertTrue(m.pending)
            self.assertFalse(m.lost)
        m.hidden.clear()  # latest preferences win, not the pending payload
        m.settle()
        m.refresh()
        self.assertEqual(m.writes, 0)
        self.assertFalse(m.pending)

    def test_lost_full_snapshot_read_does_not_reacquire_write_authority(self):
        m = Events()
        m.lose()
        m.hidden = {4}
        before = pickle.dumps(m.__dict__)
        for _ in range(3):
            self.assertEqual(m.catalog(), (12, 2, 3, 4, 55))
        self.assertEqual(pickle.dumps(m.__dict__), before)
        m.refresh()
        self.assertTrue(m.lost)
        self.assertEqual(m.writes, 0)

    def test_hard_failure_remains_revoked_after_same_binding_restabilizes(self):
        for reason in ("owner", "config", "root", "top", "stamp", "foreign_current"):
            with self.subTest(reason=reason):
                m = Events()
                saved = getattr(m, reason, None)
                if reason == "stamp":
                    m.full[0].sub = "changed"
                elif reason == "foreign_current":
                    m.current = tuple(Child(c.page, m.config) for c in m.full)
                else:
                    setattr(m, reason, object())
                m.refresh()
                self.assertTrue(m.lost)
                if reason == "stamp":
                    m.full[0].sub = ""
                elif reason == "foreign_current":
                    m.current = m.full
                else:
                    setattr(m, reason, saved)
                m.settle()
                m.hidden = {4}
                m.refresh()
                self.assertEqual(m.writes, 0)
                self.assertTrue(m.lost)

    def test_lost_filtered_or_stale_applied_snapshot_is_not_catalog_authority(self):
        m = Events()
        m.hidden = {4}
        m.refresh()
        m.lose()
        self.assertEqual(m.catalog(), ())
        m.current = m.full  # native restore alone must not rebase applied/full
        m.settle()
        self.assertEqual(m.catalog(), ())
        self.assertTrue(m.lost)

    def test_catalog_rejects_stale_order_identity_stamps_and_selection(self):
        changes = {
            "current_order": lambda m: setattr(m, "current", tuple(reversed(m.full))),
            "full_order": lambda m: setattr(m, "full", tuple(reversed(m.full))),
            "current_identity": lambda m: setattr(m, "current", tuple(
                Child(c.page, m.config) for c in m.full)),
            "item_order": lambda m: m.items.reverse(),
            "item_count": lambda m: m.items.pop(),
            "duplicate_item": lambda m: m.items.__setitem__(0, m.items[1]),
            "stamp": lambda m: setattr(m.full[0], "sub", "stale"),
            "child_parent": lambda m: setattr(m.full[0], "parent", object()),
            "box_index": lambda m: m.indices.__setitem__(0, 0),
            "top_index": lambda m: m.indices.__setitem__(1, 0),
            "config_index": lambda m: m.indices.__setitem__(2, 0),
            "negative_index": lambda m: setattr(m, "indices", [-1] * 3),
            "past_end_index": lambda m: setattr(m, "indices", [5] * 3),
            "selected_page": lambda m: setattr(m, "selected", 55),
            "selected_parent": lambda m: setattr(m, "selected_parent_ok", False),
        }
        for lost in (False, True):
            for name, change in changes.items():
                with self.subTest(lost=lost, mismatch=name):
                    m = Events()
                    m.lost = lost
                    change(m)
                    before = pickle.dumps(m.__dict__)
                    self.assertEqual(m.catalog(), ())
                    self.assertEqual(pickle.dumps(m.__dict__), before)

    def test_catalog_rejects_busy_protection_retirement_and_other_binding(self):
        for lost in (False, True):
            for field in ("processing", "own_depth", "update_depth", "native_depth",
                          "global_depth", "protection_failed", "retired",
                          "owner", "config", "root", "top"):
                with self.subTest(lost=lost, guard=field):
                    m = Events()
                    m.lost = lost
                    setattr(m, field, object() if field in (
                        "owner", "config", "root", "top") else 1)
                    before = pickle.dumps(m.__dict__)
                    self.assertEqual(m.catalog(), ())
                    self.assertEqual(pickle.dumps(m.__dict__), before)

    def test_busy_or_not_idle_defers_without_writes(self):
        for field in ("processing", "own_depth", "update_depth", "native_depth",
                      "global_depth", "idle"):
            with self.subTest(field=field):
                m = Events()
                m.hidden = {4}
                setattr(m, field, False if field == "idle" else 1)
                m.refresh()
                self.assertTrue(m.pending)
                self.assertFalse(m.lost)
                self.assertEqual(m.writes, 0)
                setattr(m, field, True if field == "idle" else 0)
                m.refresh()
                self.assertEqual(m.writes, 1)

    def test_protection_failure_never_reads_or_resumes_writes(self):
        m = Events()
        m.protection_failed = True
        m.lose()
        m.hidden = {4}
        m.refresh()
        self.assertEqual(m.catalog(), ())
        self.assertEqual(m.writes, 0)
        self.assertTrue(m.lost)


# Strip comments/string contents without moving offsets: braces and identifiers
# inside comments or NSStrings cannot accidentally satisfy a source contract.
LEX = re.compile(r'//[^\n]*|/\*.*?\*/|@?"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'', re.S)


def code_only(text):
    return LEX.sub(lambda m: " " * len(m.group()), text)


def balanced_end(code, start, opening="{", closing="}"):
    depth = 0
    for pos in range(start, len(code)):
        if code[pos] == opening:
            depth += 1
        elif code[pos] == closing:
            depth -= 1
            if depth == 0:
                return pos + 1
    raise AssertionError("unbalanced source delimiter")


def functions(text):
    masked = code_only(text)
    result = {}
    pattern = (r'(?m)^\s*(?:static\s+)?[A-Za-z_][A-Za-z_0-9\s*<>,'
               r']*?\b(R\w+|ks999_homeChannelRuntimeCatalog)\s*\([^;{}]*\)\s*\{')
    for match in re.finditer(pattern, masked):
        start = masked.index("{", match.start())
        end = balanced_end(masked, start)
        result[match.group(1)] = text[start + 1:end - 1]
    return result


def if_branches(text):
    """Balanced guards; independent of formatting and temporary variable names."""
    code = code_only(text)
    for match in re.finditer(r'\bif\s*\(', code):
        start = code.index("(", match.start())
        end = balanced_end(code, start, "(", ")")
        tail = end
        while tail < len(code) and code[tail].isspace():
            tail += 1
        if tail < len(code) and code[tail] == "{":
            stop = balanced_end(code, tail)
            body = code[tail + 1:stop - 1]
        else:
            stop = code.find(";", tail)
            body = code[tail:stop + 1]
        yield code[start + 1:end - 1], body


SOURCE = None


class SourceContracts(unittest.TestCase):
    """Static regressions only; deliberately not claimed as native execution."""
    @classmethod
    def setUpClass(cls):
        cls.raw = SOURCE.read_text(encoding="utf-8")
        cls.funcs = functions(cls.raw)

    def body(self, name):
        self.assertTrue(name in self.funcs, "missing documented runtime entry: " + name)
        return code_only(self.funcs[name])

    def closure(self, name):
        seen, pending, parts = set(), [name], []
        while pending:
            current = pending.pop()
            if current in seen:
                continue
            seen.add(current)
            text = self.body(current)
            parts.append(text)
            pending.extend(n for n in re.findall(r'\b(R\w+)\s*\(', text)
                           if n in self.funcs and n not in seen)
        return "\n".join(parts)

    def test_transient_coherence_failure_is_pending_not_lose(self):
        branches = [(guard, body) for guard, body in if_branches(
            self.funcs["RRefreshOnce"]) if re.search(r'!\s*RCoherent\s*\(', guard)]
        self.assertTrue(branches, "missing refresh coherence-failure guard")
        for _, body in branches:
            self.assertRegex(body, r'\b\w+\.pending\s*=\s*YES\b')
            self.assertNotRegex(body, r'\bRLose\s*\(')
            self.assertRegex(body, r'\breturn\s*;')

    def test_hard_refresh_guards_still_revoke_write_lease(self):
        branches = list(if_branches(self.funcs["RRefreshOnce"]))
        for call in ("RLease", "RFullValid"):
            matches = [body for guard, body in branches
                       if re.search(r'!\s*' + call + r'\s*\(', guard)]
            self.assertTrue(matches, call + " hard guard missing")
            self.assertTrue(any(re.search(r'\bRLose\s*\(', b) for b in matches))
        mismatches = [body for guard, body in branches
                      if "RSame" in guard and ".applied" in guard and ".full" in guard]
        self.assertTrue(mismatches, "foreign current array must revoke")
        self.assertTrue(any(re.search(r'\bRLose\s*\(', b) for b in mismatches))
        prefix = self.body("RRefreshOnce").split("RPut(")[0]
        self.assertIn(".lost", prefix)
        self.assertIn(".protectionFailed", prefix)
        self.assertNotRegex(self.raw, r'\b\w+\.lost\s*=\s*NO\b',
                            "catalog recovery must not revive a lost write lease")

    def test_binding_is_structural_and_lease_still_requires_not_lost(self):
        binding = self.body("RBinding")
        self.assertNotRegex(binding, r'\.lost\b|\bRLease\s*\(')
        for required in ("RRole", ".root", ".top", ".box", ".config"):
            self.assertIn(required, binding)
        lease = self.body("RLease")
        self.assertRegex(lease, r'!\s*\w+\.lost\b')
        self.assertRegex(lease, r'\bRBinding\s*\(')

    def test_matches_preserves_original_structural_checks_without_lease(self):
        matches = self.body("RMatches")
        self.assertNotRegex(self.closure("RMatches"), r'\bRLease\s*\(|\.lost\b')
        raw = self.funcs["RMatches"]
        for getter in ("childrenConfig", "viewItems", "selectedIndex", "selectedVC", "cubePageId"):
            self.assertIn('@"' + getter + '"', raw)
        for check in ("RStamps", "RSame", "RNumber", "RExact", "RUnder",
                      "parentViewController", "selected.parentViewController"):
            self.assertIn(check, matches)
        self.assertNotIn("childViewControllers", matches)
        self.assertNotIn("viewControllers", matches)
        coherent = self.body("RCoherent")
        self.assertRegex(coherent, r'\bRLease\s*\(')
        self.assertRegex(coherent, r'\bRMatches\s*\(')

    def test_catalog_is_read_only_including_reachable_helpers(self):
        body = self.closure("ks999_homeChannelRuntimeCatalog")
        self.assertNotRegex(body, r'\b(?:RLose|RPut|RBind|RDiscover|RRefresh\w*|ROrigSet|ROrigUpdate)\s*\(')
        # Equality !=/== is allowed, property assignment/increment is not.
        self.assertNotRegex(body, r'\b\w+\.(?:lost|pending|revision|full|stamps|applied|processing|'
                            r'enteringOwn|ownDepth|updateDepth|nativeDepth|protectionFailed)'
                            r'\s*(?:=(?!=)|\+=|-=|\+\+|--)')
        self.assertNotRegex(body, r'(?:\+\+|--)\s*\w+\.\w+')
        self.assertNotRegex(body, r'\bdispatch_(?:async|sync|after)\s*\(')

    def test_catalog_checks_busy_binding_stamps_protection_and_retirement(self):
        reachable = self.closure("ks999_homeChannelRuntimeCatalog")
        for field in ("ownDepth", "updateDepth", "nativeDepth", "processing", "protectionFailed"):
            self.assertRegex(reachable, r'\.' + field + r'\b')
        for check in ("RUpdateDepth", "RBinding", "RFullValid", "RRetiredConfigs", "RMatches"):
            self.assertIn(check, reachable)
        self.assertIn("isMainThread", self.body("ks999_homeChannelRuntimeCatalog"))

    def test_catalog_lost_path_requires_full_applied_current_identity(self):
        reachable = self.closure("ks999_homeChannelRuntimeCatalog")
        self.assertRegex(reachable, r'\.lost\b')
        # RSame is pointer-ordered, never ID/value equality. Allow a local current
        # or a direct RGet, and either full/current or full/applied + applied/current.
        calls = []
        for match in re.finditer(r'\bRSame\s*\(', reachable):
            start = reachable.index("(", match.start())
            end = balanced_end(reachable, start, "(", ")")
            calls.append(reachable[start + 1:end - 1])
        self.assertTrue(any(".applied" in c for c in calls), "missing applied identity gate")
        self.assertTrue(any(".full" in c for c in calls), "lost read needs complete full identity gate")
        self.assertGreaterEqual(len(calls), 2, "need full/applied and native current identity gates")
        self.assertRegex(self.body("RSame"), r'\[\w+ count\]\s*!=\s*\[\w+ count\]')
        self.assertRegex(self.body("RSame"), r'\w+\[\w+\]\s*!=\s*\w+\[\w+\]')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=(
        Path(__file__).resolve().parents[1] / "Sources" / "KS999HomeChannelRuntime.m"))
    parser.add_argument("--model-only", action="store_true")
    parser.add_argument('-q', '--quiet', action='store_true')
    args = parser.parse_args()
    global SOURCE
    SOURCE = args.source
    suite = unittest.TestSuite()
    suite.addTests(unittest.defaultTestLoader.loadTestsFromTestCase(RecoveryEvents))
    if not args.model_only:
        suite.addTests(unittest.defaultTestLoader.loadTestsFromTestCase(SourceContracts))
    outcome = unittest.TextTestRunner(verbosity=0 if args.quiet else 2).run(suite)
    return 0 if outcome.wasSuccessful() else 1


if __name__ == "__main__":
    sys.exit(main())
