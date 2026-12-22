#!/usr/bin/env python3
"""Auto-next installation: production source contracts + independent event model.

No compilation, UIKit, dyld/libdispatch execution, or device behavior is claimed.
Only this file and the production Main/native installer are read; no other test
modules are imported and no files are written.
"""
from collections import deque
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
MAIN = (ROOT / "Hooks/KS999Main.xm").read_text()
HOOK = (ROOT / "Hooks/KS999AutoScrollNextHooks.xm").read_text()


def clean(source):
    """Remove comments, preserving strings/characters and their escapes."""
    token = r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|//[^\n]*|/\*[\s\S]*?\*/'
    return re.sub(token, lambda m: " " if m[0].startswith(("//", "/*")) else m[0], source)


def body(source, signature):
    """Read a balanced production body, skipping braces inside literals."""
    source = clean(source)
    at = source.find(signature)
    if at < 0:
        raise AssertionError("Missing production entry: " + signature)
    start = source.index("{", at + len(signature))
    tokens = re.finditer(r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'|[{}]', source[start:])
    depth = 0
    for token in tokens:
        if token[0] == "{":
            depth += 1
        elif token[0] == "}":
            depth -= 1
            if depth == 0:
                return source[start + 1:start + token.start()]
    raise AssertionError("Unclosed production entry: " + signature)


def compact(source):
    return re.sub(r"\s+", "", clean(source))


class ProductionWiring(unittest.TestCase):
    def test_legacy_contract_and_optional_readiness_are_separate(self):
        legacy = body(MAIN, "static BOOL ks999_installHooks(void)")
        self.assertNotIn("AutoScrollNext", legacy)
        self.assertIn("ks999_installStartupMuteHooks();", legacy)
        old_result = ("return installedHotEntry && installedSidebar && installedSettings && "
                      "installedSplash && installedCubeBottomBar && installedViewports && "
                      "installedFeaturedAds && installedLivePreview && installedFollowDetail && "
                      "installedQuicksilver;")
        self.assertIn(compact(old_result), compact(legacy))
        pending = body(MAIN, "static BOOL ks999_installPendingHooks(void)")
        self.assertEqual(compact(pending), compact("""
            static BOOL installedLegacy;
            if (!installedLegacy) installedLegacy = ks999_installHooks();
            BOOL installedAutoScrollNext = ks999_installAutoScrollNextIfNeeded();
            return installedLegacy && installedAutoScrollNext;
        """))

    def test_auto_success_is_cached_but_hook_keeps_its_own_init_gate(self):
        self.assertRegex(clean(MAIN), r"(?m)^BOOL ks999_installAutoScrollNextHooks\(void\);")
        cached = body(MAIN, "static BOOL ks999_installAutoScrollNextIfNeeded(void)")
        self.assertEqual(compact(cached), compact("""
            static BOOL installed;
            if (!installed) installed = ks999_installAutoScrollNextHooks();
            else (void)ks999_installAutoScrollNextHooks();
            return installed && ks999_autoScrollNextLiveHooksReady();
        """))
        # One declaration and two retry-capable call sites.
        self.assertEqual(len(re.findall(r"\bks999_installAutoScrollNextHooks\s*\(", clean(MAIN))), 3)
        native = compact(body(HOOK, "BOOL ks999_installAutoScrollNextHooks(void)"))
        self.assertTrue(native.startswith("staticBOOLinstalled;if(installed){"))
        self.assertIn("ks999_installNextLiveIfAvailable();", native)
        self.assertIn("returnYES;", native)
        self.assertEqual(native.count("%init("), 1)
        self.assertLess(native.index("returnNO;"), native.index("%init("))
        self.assertLess(native.index("%init("), native.index("installed=YES;"))
        # A trailing exception-to-NO path is legal; only successful registration
        # sets the native installed gate, before returning YES.
        self.assertEqual(native.count("installed=YES;"), 1)
        self.assertIn("installed=YES;returnYES;", native)

    def test_ctor_keeps_startup_mute_order_and_early_auto_attempt(self):
        ctor = body(MAIN, "%ctor")
        calls = ["ks999_prepareStartupMute", "ks999_installStartupMuteHooks",
                 "ks999_installSplashHooks", "ks999_installBottomBarHooks",
                 "ks999_installViewportHooks", "ks999_installFeaturedAdHooks",
                 "ks999_installLivePreviewHooks", "ks999_installFollowDetailHooks",
                 "ks999_installQuicksilverHooks", "ks999_installHotEntryHooks",
                 "ks999_installAutoScrollNextIfNeeded"]
        indices = [ctor.index(name + "(") for name in calls]
        self.assertEqual(indices, sorted(indices))
        for call in calls:
            self.assertEqual(ctor.count(call + "("), 1)
        self.assertLess(indices[-1], ctor.index("dispatch_async("))
        self.assertNotIn("ks999_installAutoScrollNextHooks(", ctor)

    def test_one_image_source_and_one_pending_owner_without_timers(self):
        source = clean(MAIN)
        self.assertEqual(source.count("dispatch_source_create("), 1)
        self.assertEqual(source.count("_dyld_register_func_for_add_image("), 1)
        self.assertEqual(source.count("dispatch_source_set_event_handler("), 1)
        self.assertEqual(source.count("dispatch_source_merge_data("), 1)
        self.assertNotRegex(source, r"NSTimer|CADisplayLink|DISPATCH_SOURCE_TYPE_TIMER|dispatch_after\s*\(|dispatch_source_set_timer\s*\(|\b(?:sleep|usleep)\s*\(")
        ctor = body(MAIN, "%ctor")
        bootstrap = body(ctor, "dispatch_async(dispatch_get_main_queue(), ^")
        before_handler = bootstrap[:bootstrap.index("dispatch_source_set_event_handler(")]
        self.assertTrue(compact(before_handler).startswith("if(ks999_installPendingHooks())return;"))
        self.assertIn("DISPATCH_SOURCE_TYPE_DATA_OR,0,0,dispatch_get_main_queue()", compact(before_handler))
        self.assertIn("if(!ks999_imageLoads)return;", compact(before_handler))
        self.assertLess(bootstrap.index("dispatch_resume("), bootstrap.index("_dyld_register_func_for_add_image("))
        self.assertIn("_dyld_register_func_for_add_image(ks999_imageAdded);", bootstrap)
        handler = body(bootstrap, "dispatch_source_set_event_handler(")
        self.assertEqual(compact(handler), compact("""
            if (ks999_installPendingHooks()) {
                dispatch_source_t source = ks999_imageLoads;
                ks999_imageLoads = nil;
                if (source) dispatch_source_cancel(source);
            }
        """))
        self.assertEqual(source.count("ks999_installPendingHooks()"), 2)
        self.assertNotIn("ks999_installHooks()", handler)

    def test_dyld_callback_does_not_read_source_off_main_or_merge_cancelled_source(self):
        callback = body(MAIN, "static void ks999_imageAdded(")
        self.assertEqual(compact(callback), compact("""
            dispatch_async(dispatch_get_main_queue(), ^{
                if (ks999_imageLoads) dispatch_source_merge_data(ks999_imageLoads, 1);
            });
        """))
        # Every source access is either static storage or inside these two
        # main-queue blocks. Cancellation clears the shared pointer first.
        declaration = "static dispatch_source_t ks999_imageLoads;"
        remaining = clean(MAIN).replace(declaration, "", 1).replace(callback, "", 1)
        bootstrap = body(body(MAIN, "%ctor"), "dispatch_async(dispatch_get_main_queue(), ^")
        remaining = remaining.replace(bootstrap, "", 1)
        self.assertNotIn("ks999_imageLoads", remaining)


class InstallationModel:
    """Independent readiness/queue model, NOT the Objective-C implementation."""
    def __init__(self, legacy_ready=False, auto_state="missing"):
        self.legacy_ready = legacy_ready
        self.auto_state = auto_state  # missing, unsupported ABI, or ready
        self.legacy_installed = self.auto_installed = self.hook_installed = False
        self.settings_work = False
        self.legacy_calls = self.auto_calls = self.hook_inits = 0
        self.source = None
        self.registrations = self.creations = self.cancellations = 0
        self.merges = self.skipped_merges = 0
        self.queued = deque()
        self.pending_data = False

    def native_auto_installer(self):
        if self.hook_installed:
            return True
        if self.auto_state != "ready":
            return False
        self.hook_inits += 1
        self.hook_installed = True
        return True

    def try_auto(self):
        if not self.auto_installed:
            self.auto_calls += 1
            self.auto_installed = self.native_auto_installer()
        return self.auto_installed

    def attempt_pending(self):
        if not self.legacy_installed:
            self.legacy_calls += 1
            self.legacy_installed = self.legacy_ready
            self.settings_work = self.legacy_ready
        self.try_auto()
        return self.legacy_installed and self.auto_installed

    def boot(self):
        self.try_auto()  # Early ctor probe; success is remembered by main.
        if not self.attempt_pending():
            self.source = object()
            self.creations += 1
            self.registrations += 1

    def image_added(self):
        self.queued.append("merge")  # dyld only enqueues a main-queue block.

    def drain_one(self):
        event = self.queued.popleft()
        if event == "merge":
            if self.source is None:
                self.skipped_merges += 1
            else:
                self.merges += 1
                if not self.pending_data:
                    self.pending_data = True
                    self.queued.append("handler")
        else:
            self.pending_data = False
            if self.source is not None and self.attempt_pending():
                self.source = None  # Withdraw source before cancel.
                self.cancellations += 1

    def drain(self):
        while self.queued:
            self.drain_one()


class EventSequences(unittest.TestCase):
    def test_legacy_ready_auto_missing_then_real_image_makes_auto_ready(self):
        model = InstallationModel(legacy_ready=True)
        model.boot()
        self.assertTrue(model.settings_work)
        self.assertIsNotNone(model.source)
        self.assertEqual(model.legacy_calls, 1)
        model.auto_state = "ready"
        model.image_added()
        model.drain()
        self.assertTrue(model.auto_installed)
        self.assertEqual(model.hook_inits, 1)
        self.assertEqual(model.legacy_calls, 1)
        self.assertEqual((model.creations, model.registrations, model.cancellations), (1, 1, 1))
        self.assertIsNone(model.source)

    def test_unsupported_abi_does_not_disable_legacy_or_self_poll(self):
        model = InstallationModel(legacy_ready=True, auto_state="unsupported ABI")
        model.boot()
        self.assertTrue(model.settings_work)
        before = model.auto_calls
        model.drain()  # No image callback => no work, regardless of elapsed time.
        self.assertEqual(model.auto_calls, before)
        for _ in range(5):
            model.image_added()
            model.drain()
        self.assertEqual(model.auto_calls, before + 5)
        self.assertEqual(model.legacy_calls, 1)
        self.assertEqual(model.hook_inits, 0)
        self.assertEqual(model.cancellations, 0)
        self.assertIsNotNone(model.source)
        self.assertFalse(model.queued)

    def test_auto_success_stops_recalling_it_while_legacy_is_pending(self):
        model = InstallationModel(auto_state="ready")
        model.boot()
        self.assertEqual(model.auto_calls, 1)  # No duplicate async startup call.
        for _ in range(4):
            model.image_added()
            model.drain()
        self.assertFalse(model.settings_work)
        self.assertEqual(model.auto_calls, 1)
        model.legacy_ready = True
        model.image_added()
        model.drain()
        self.assertTrue(model.settings_work)
        self.assertIsNone(model.source)
        self.assertEqual((model.auto_calls, model.hook_inits), (1, 1))

    def test_legacy_never_reenters_after_success_even_if_auto_stays_missing(self):
        model = InstallationModel()
        model.boot()
        model.legacy_ready = True
        model.image_added()
        model.drain()
        calls = model.legacy_calls
        for _ in range(20):
            model.image_added()
            model.drain()
        self.assertEqual(model.legacy_calls, calls)
        self.assertTrue(model.settings_work)
        self.assertFalse(model.auto_installed)

    def test_both_ready_avoid_source_and_native_init_is_idempotent(self):
        model = InstallationModel(legacy_ready=True, auto_state="ready")
        model.boot()
        self.assertEqual((model.legacy_calls, model.auto_calls, model.hook_inits), (1, 1, 1))
        self.assertEqual((model.creations, model.registrations), (0, 0))
        for _ in range(10):
            self.assertTrue(model.native_auto_installer())
            model.attempt_pending()
        self.assertEqual((model.legacy_calls, model.auto_calls, model.hook_inits), (1, 1, 1))

    def test_burst_coalescing_and_queued_callbacks_after_cancel_are_safe(self):
        model = InstallationModel(legacy_ready=True)
        model.image_added()  # Defensive null-source callback before setup.
        model.drain()
        self.assertEqual(model.skipped_merges, 1)
        model.boot()
        model.auto_state = "ready"
        model.image_added()
        model.image_added()
        model.drain_one()  # First merge queues the event handler.
        model.drain_one()  # Second merge coalesces into the same handler.
        model.image_added()  # Its queued merge will run after cancellation.
        model.drain()
        self.assertEqual((model.merges, model.skipped_merges), (2, 2))
        self.assertEqual((model.hook_inits, model.cancellations), (1, 1))
        calls = (model.auto_calls, model.legacy_calls)
        for _ in range(5):
            model.image_added()
        model.drain()
        self.assertEqual((model.auto_calls, model.legacy_calls), calls)
        self.assertEqual(model.skipped_merges, 7)


if __name__ == "__main__":
    unittest.main(verbosity=2)
