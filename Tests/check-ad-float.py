#!/usr/bin/env python3
"""Source contracts + independent event-sequence model; NOT UIKit/runtime tests."""
from dataclasses import dataclass
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "Sources/KS999AdFloat.m").read_text()
HEADER = (ROOT / "Sources/KS999AdFloat.h").read_text()


@dataclass(eq=False)
class Pan:
    hidden: bool = False
    kind: str = "KSPendantPanView"
    parent: object = None
    window: object = None
    child: object = None
    child_kind: str = "KSPendantSuspensionView"
    child_attached: bool = True


@dataclass(eq=False)
class Component:
    pan: object
    kind: str = "KSPendantOperatingComponent"


class Events:
    """Logical identities/lease rights only; no simulated UIView implementation."""
    def __init__(self, prehidden=False):
        self.pan = Pan(prehidden, parent=object(), window=object(), child=object())
        self.owner = Component(self.pan)
        self.config = object()
        self.enabled = False
        self.leases = {}
        self.writes = []
        self.native = dict(show=0, update=0, hide=0, setter=0)
        self.depth = 0
        self.singleton_reads = 0

    def binding(self, comp):
        pan = comp.pan if isinstance(comp, Component) else None
        if (comp is not self.owner or comp.kind != "KSPendantOperatingComponent"
                or not isinstance(pan, Pan) or pan.kind != "KSPendantPanView"
                or self.config is None or pan.parent is None or pan.window is None
                or pan.child is None or not pan.child_attached or pan.child_kind not in
                ("KSPendantSuspensionView", "KSPendantAdsorptionView")):
            return None
        return comp, pan, self.config, pan.parent, pan.window, pan.child

    def valid(self, lease):
        return self.binding(lease[0]) == lease

    def write(self, pan, value):
        self.writes.append((pan, value))
        pan.hidden = value

    def release(self, comp=None, restore=False):
        for pan, lease in list(self.leases.items()):
            if comp is not None and lease[0] is not comp:
                continue
            del self.leases[pan]
            if restore and self.valid(lease) and pan.hidden:
                self.write(pan, False)

    def refresh(self, comp=None):
        if not self.enabled:
            self.release(restore=True)
            return
        self.singleton_reads += 2
        self.leases = {p: l for p, l in self.leases.items() if self.valid(l)}
        if comp is not None and comp is not self.owner:
            return
        lease = self.binding(self.owner)
        if lease and not lease[1].hidden:
            self.leases[lease[1]] = lease
            self.write(lease[1], True)

    def toggle(self, enabled):
        self.enabled = enabled
        self.refresh()

    def show(self, comp=None, make_visible=False):
        comp = comp or self.owner
        self.depth += 1
        try:
            self.native["show"] += 1
            if make_visible and isinstance(comp.pan, Pan):
                comp.pan.hidden = False  # Native write, not a plugin write.
            if self.depth == 1:
                self.refresh(comp)
        finally:
            self.depth -= 1

    def update(self, comp=None, build_child=True, make_visible=False, throws=False):
        comp = comp or self.owner
        self.depth += 1
        try:
            self.native["update"] += 1
            if throws:
                raise ValueError("native exception")
            pan = getattr(comp, "pan", None)
            if isinstance(pan, Pan):
                if build_child:
                    if pan.child is None:
                        pan.child = object()
                    pan.child_attached = True
                if make_visible:
                    pan.hidden = False  # Native write, not a plugin write.
            if self.depth == 1:
                self.refresh(comp)
        finally:
            self.depth -= 1

    def hide(self, comp=None):
        comp = comp or self.owner
        comp = comp or self.owner
        self.depth += 1
        try:
            self.native["hide"] += 1
            comp.pan.hidden = True
        finally:
            self.release(comp, restore=False)
            self.depth -= 1

    def setter(self, new, throws=False):
        comp = self.owner
        self.depth += 1
        try:
            self.release(comp, restore=True)
            self.native["setter"] += 1
            if throws:
                raise ValueError("native exception")
            comp.pan = new
            if self.depth == 1:
                self.refresh(comp)
        finally:
            self.depth -= 1


class SourceContracts(unittest.TestCase):
    def test_public_surface_and_budget(self):
        for api in ("ks999_installAdFloatHooks", "ks999_refreshAdFloat"):
            self.assertIn(api, HEADER)
            self.assertIn(api, SOURCE)
        self.assertLessEqual(len(SOURCE.splitlines()), 300)
        self.assertNotIn("%hook", SOURCE)
        self.assertNotIn("constructor", SOURCE)

    def test_four_precise_hooks_update_is_optional(self):
        self.assertEqual(len(re.findall(r"\bMSHookMessageEx\(", SOURCE)), 4)
        install = SOURCE[SOURCE.index("BOOL ks999_installAdFloatHooks(void) {"):]
        preflight = install[:install.index("MSHookMessageEx(")]
        for selector in ("showPendant", "hiddenPendant", "setPendantPanView:"):
            self.assertIn("@selector(" + selector + ")", preflight)
        self.assertEqual(preflight.count('"v16@0:8"'), 3)
        self.assertIn('sel_registerName("updatePendant")', preflight)
        self.assertIn('if (supportsUpdate)', install)
        self.assertEqual(preflight.count('"v24@0:8@16"'), 1)
        self.assertEqual(preflight.count('"@16@0:8"'), 2)
        self.assertIn("method_getTypeEncoding", SOURCE)
        self.assertIn("class_getClassMethod", SOURCE)

    def test_object_ivar_protocol_encoding(self):
        gate = SOURCE[SOURCE.index("static BOOL ks999_adObjectSlotType("):SOURCE.index("static id ks999_adSlot(")]
        self.assertIn("type[0] == '@' && type[1] != '?'", gate)
        # Independent encoding model, not execution of Objective-C/UIKit.
        accepts = lambda t: bool(t) and t[0] == "@" and t[1:2] != "?"
        for encoding in ("@", '@"KSPendantOperatingComponent"',
                         '@"<KSPendantOperatingProtocol>"',
                         '@"KSPendantOperatingComponent<KSPendantOperatingProtocol>"'):
            self.assertTrue(accepts(encoding), encoding)
        for encoding in (None, "", "@?", "^@", "#", "B", "q", "{pair=qq}"):
            self.assertFalse(accepts(encoding), encoding)
        slot = SOURCE[SOURCE.index("static id ks999_adSlot("):SOURCE.index("static id ks999_adSingleton(")]
        self.assertLess(slot.index("ks999_adObjectSlotType(type)"), slot.index("object_getIvar(owner, slot)"))
        self.assertIn("ks999_adIs(value, className)", slot)

    def test_no_lazy_getters_and_precise_owner(self):
        self.assertIn("object_getIvar(owner, slot)", SOURCE)
        self.assertIn("ivar_getTypeEncoding(slot)", SOURCE)
        for slot in ("_pendantPanView", "_operatingComponent", "_pendantConfig",
                     "_suspensionView", "_adsorptionView"):
            self.assertIn('"' + slot + '"', SOURCE)
        self.assertNotIn("@selector(pendantPanView)", SOURCE)
        self.assertIn("object_getClass(object) == cls", SOURCE)
        self.assertIn("pan.superview == parent", SOURCE)
        self.assertIn("pan.window == window", SOURCE)
        self.assertIn("child.superview == pan", SOURCE)

    def test_original_once_and_native_order(self):
        for kind in ("Hide", "Set"):
            calls = re.findall(r"ks999_ad" + kind + r"Original\(self, command[^;]*;", SOURCE)
            self.assertEqual(len(calls), 1)
        show = SOURCE[SOURCE.index("static void ks999_adDisplay(id"):SOURCE.index("static void ks999_adHide(id")]
        hide = SOURCE[SOURCE.index("static void ks999_adHide(id"):SOURCE.index("static void ks999_adSet(id")]
        setter = SOURCE[SOURCE.index("static void ks999_adSet(id"):SOURCE.index("BOOL ks999_installAdFloatHooks(void) {")]
        update_callback = SOURCE[SOURCE.index("static void ks999_adUpdate(id"):SOURCE.index("static void ks999_adHide(id")]
        self.assertEqual(show.count('original(self, command);'), 1)
        self.assertEqual(update_callback.count("ks999_adDisplay(self, command, ks999_adUpdateOriginal);"), 1)
        self.assertIn("static void ks999_adDisplay(id self, SEL command, void (*original)(id, SEL))", SOURCE)
        self.assertIn('ks999_adDisplay(self, command, ks999_adShowOriginal);', show)
        self.assertLess(show.index("original(self, command);"), show.index("ks999_adReconcile(self)"))
        self.assertLess(hide.index("ks999_adHideOriginal("), hide.index("ks999_adRelease(self, NO)"))
        self.assertLess(setter.index("ks999_adRelease(self, YES)"), setter.index("ks999_adSetOriginal("))
        self.assertLess(setter.index("ks999_adSetOriginal("), setter.index("ks999_adReconcile(self)"))
        for callback in (show, hide, setter):
            self.assertIn("NSThread.isMainThread", callback)
            self.assertIn("@finally", callback)
            self.assertIn("ks999_adDepth--", callback)

    def test_only_hidden_lease_writes_and_notification(self):
        self.assertEqual(len(re.findall(r"pan\.hidden\s*=", SOURCE)), 2)
        self.assertIn("if (pan.hidden) return", SOURCE)
        self.assertIn("ks999_adLeaseMatches(lease) && pan.hidden", SOURCE)
        self.assertNotIn("keyEnumerator", SOURCE)
        self.assertIn("@property(nonatomic, weak)", SOURCE)
        self.assertIn("KS999AdFloatPreferencesDidChangeNotification", SOURCE)
        self.assertIn("queue:NSOperationQueue.mainQueue", SOURCE)
        self.assertIn("pass < 2", SOURCE)
        release = SOURCE[SOURCE.index("static void ks999_adRelease("):SOURCE.index("static void ks999_adCommit(")]
        self.assertLess(release.index("if (!restore) return;"),release.index("ks999_adSingleton"))
        self.assertIn('ks999_adSingleton(@"KSPendantViewService")', release)
        for forbidden in ("removeFromSuperview", "closeAction", "NSTimer", "NSURLSession",
                          "setFrame:", "setAlpha:", "reloadData", "UIWindowScene", "%orig"):
            self.assertNotIn(forbidden, SOURCE)
        reconcile = SOURCE[SOURCE.index("static void ks999_adReconcile("):SOURCE.index("void ks999_refreshAdFloat(void) {")]
        off = reconcile.index("if (!ks999_isAdFloatHiddenEnabled()) { ks999_adRelease(nil, YES); return; }")
        singleton = reconcile.index("ks999_adService = ks999_adSingleton")
        self.assertLess(off, singleton)


class EventSequences(unittest.TestCase):
    def test_10118_show_before_first_child_then_update(self):
        # Captured order 33 / 50 / 53 / 57: native update builds the child before reconciliation.
        e = Events(); e.pan.child = None; e.toggle(True); e.show(make_visible=True)
        self.assertFalse(e.pan.hidden); self.assertEqual(e.writes, [])
        e.update()
        self.assertTrue(e.pan.hidden); self.assertEqual(e.writes, [(e.pan, True)])
        e.update(); self.assertEqual(len(e.writes), 1)
        self.assertEqual(e.native["show"], 1); self.assertEqual(e.native["update"], 2)
        e.toggle(False); self.assertFalse(e.pan.hidden)

    def test_update_without_child_or_after_native_exception_does_not_write(self):
        e = Events(); e.pan.child = None; e.toggle(True); e.show()
        e.update(build_child=False)
        with self.assertRaisesRegex(ValueError, "native exception"):
            e.update(throws=True)
        self.assertEqual(e.writes, [])
        self.assertFalse(e.pan.hidden)
        self.assertEqual(e.depth, 0)
        e.update()
        self.assertEqual(e.writes, [(e.pan, True)])

    def test_cold_off_then_on_off(self):
        e = Events()
        e.refresh(); e.show(); e.setter(e.pan)
        self.assertEqual(e.singleton_reads, 0)
        self.assertEqual(e.writes, [])
        e.toggle(True); e.toggle(False)
        self.assertEqual(e.writes, [(e.pan, True), (e.pan, False)])

    def test_native_hide_wins_and_prehidden_is_not_owned(self):
        e = Events(); e.toggle(True); e.hide(); e.toggle(False)
        self.assertTrue(e.pan.hidden)
        self.assertEqual(e.writes, [(e.pan, True)])
        self.assertEqual(e.native["hide"], 1)
        e = Events(prehidden=True); e.toggle(True); e.toggle(False)
        self.assertEqual(e.writes, [])
        self.assertTrue(e.pan.hidden)

    def test_repeated_show_and_native_visible_again(self):
        e = Events(); e.toggle(True)
        e.show(); e.show()
        self.assertEqual(e.writes, [(e.pan, True)])
        e.show(make_visible=True)
        self.assertEqual(e.writes, [(e.pan, True), (e.pan, True)])
        self.assertEqual(e.native["show"], 3)
        e.toggle(False)
        self.assertFalse(e.pan.hidden)

    def test_setter_returns_old_before_capturing_new_exactly_once(self):
        e = Events(); e.toggle(True)
        old = e.pan
        new = Pan(parent=old.parent, window=old.window, child=object())
        e.setter(new)
        self.assertEqual(e.native["setter"], 1)
        self.assertEqual(e.writes, [(old, True), (old, False), (new, True)])
        e.toggle(False)
        self.assertFalse(new.hidden)
        self.assertEqual(e.depth, 0)

    def test_unannounced_replacement_never_restores_old(self):
        e = Events(); e.toggle(True)
        old = e.pan
        new = Pan(parent=old.parent, window=old.window, child=object())
        e.owner.pan = new
        e.refresh(); e.toggle(False)
        self.assertTrue(old.hidden)
        self.assertFalse(new.hidden)
        self.assertNotIn((old, False), e.writes)

    def test_foreign_binding_changes_forbid_replay(self):
        changes = {
            "parent": lambda e: setattr(e.pan, "parent", object()),
            "window": lambda e: setattr(e.pan, "window", object()),
            "config": lambda e: setattr(e, "config", object()),
            "owner": lambda e: setattr(e, "owner", Component(e.pan)),
            "child": lambda e: setattr(e.pan, "child", object()),
            "unmounted": lambda e: setattr(e.pan, "window", None),
        }
        for name, change in changes.items():
            with self.subTest(name=name):
                e = Events(); e.toggle(True); change(e); e.toggle(False)
                self.assertEqual(e.writes, [(e.pan, True)])

    def test_wrongclass_missingconfig_detachedchild(self):
        for field, value in (("kind", "OtherView"), ("child_kind", "UIImageView"),
                             ("child_attached", False), ("window", None)):
            e = Events(); setattr(e.pan, field, value); e.toggle(True)
            self.assertEqual(e.writes, [])
        e = Events(); e.config = None; e.toggle(True)
        self.assertEqual(e.writes, [])
        e = Events(); e.owner.kind = "OtherComponent"; e.toggle(True)
        self.assertEqual(e.writes, [])

    def test_foreign_show_and_native_exception(self):
        e = Events(); e.toggle(True)
        foreign = Component(Pan(parent=e.pan.parent, window=e.pan.window, child=object()))
        e.show(foreign)
        self.assertFalse(foreign.pan.hidden)
        with self.assertRaisesRegex(ValueError, "native exception"):
            e.setter(None, throws=True)
        self.assertEqual(e.native["setter"], 1)
        self.assertEqual(e.depth, 0)
        self.assertEqual(e.leases, {})


if __name__ == "__main__":
    print("Evidence scope: source contracts + independent logical event model; NOT UIKit/device execution.")
    unittest.main(verbosity=2)
