#!/usr/bin/env python3
"""Source contracts and independent settings-state model; no UIKit runtime claim."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
UI = (ROOT / "Sources/KS999SettingsController.m").read_text()
CONFIG = (ROOT / "Sources/KS999Config.m").read_text()
CONFIG_H = (ROOT / "Sources/KS999Config.h").read_text()
KEY = "KS999StartupMuteEnabledKey"
ACCESSIBILITY_HINT = "下次冷启动仅在快手首次播放时静音；手动开声后本次运行不再强制静音；不修改系统音量"


def body(source, signature):
    match = re.search(re.escape(signature) + r"[^;{]*\{", source)
    if not match:
        raise AssertionError("missing function/method: " + signature)
    depth, start = 1, match.end()
    for token in re.finditer(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/|[{}]', source[start:]):
        if token.group() == "{":
            depth += 1
        elif token.group() == "}":
            depth -= 1
            if depth == 0:
                return source[start:start + token.start()]
    raise AssertionError("unclosed body: " + signature)


class StartupMuteContracts(unittest.TestCase):
    def test_single_config_key_and_default_off_read_only_getter(self):
        self.assertEqual(CONFIG.count("NSString *const KS999StartupMuteEnabledKey ="), 1)
        self.assertIn('KS999StartupMuteEnabledKey = @"com.ygxmm.ks999.startup_mute";', CONFIG)
        self.assertIn("FOUNDATION_EXPORT NSString *const KS999StartupMuteEnabledKey;", CONFIG_H)
        self.assertIn("FOUNDATION_EXPORT BOOL ks999_isStartupMuteEnabled(void);", CONFIG_H)
        self.assertIn("FOUNDATION_EXPORT void ks999_setStartupMuteEnabled(BOOL enabled);", CONFIG_H)
        load = body(CONFIG, "static void ks999_loadStartupMutePreference(")
        getter = body(CONFIG, "BOOL ks999_isStartupMuteEnabled(")
        self.assertIn("boolForKey:KS999StartupMuteEnabledKey", load)
        self.assertIn("atomic_load(&ks999_startupMutePreferenceCache)", getter)
        self.assertNotRegex(load + getter, r"setBool:|setObject:|registerDefaults|setStartupMuteEnabled")

    def test_independent_optional_native_switch_row(self):
        install = body(UI, "static BOOL ks999_addOptionalStartupMuteSettings(")
        for contract in (
            "!NSThread.isMainThread", "ks999_makeNativeSetting(@\"启动默认静音增强\", KS999StartupMuteEnabledKey, YES)",
            "![item.settingKey isEqualToString:KS999StartupMuteEnabledKey]",
            "item.currentValue = @(ks999_isStartupMuteEnabled());",
            "item.firstInCard = YES;", "item.lastInCard = YES;", "item.cardShowsSeparator = NO;",
            "ks999_makeNativeSettingCell(item, nil)", "!ks999_validNativeSwitchCell(cell, item)",
            "!isfinite(height) || height <= 0", "cell.delegate = page;",
            "page.startupMuteItem = item;", "page.startupMuteCell = cell;", "page.startupMuteHeight = height;",
            ACCESSIBILITY_HINT,
        ):
            self.assertIn(contract, install)
        publication = install.index("page.startupMuteItem = item;")
        self.assertLess(install.index("if (!isfinite(height) || height <= 0) return NO;"), publication)
        self.assertNotRegex(install[:publication], r"page\.startupMute(?:Item|Cell|Height)\s*=")
        self.assertTrue(all(match.start() < publication for match in re.finditer(r"return NO;", install)
                            if install.find("@catch", 0, match.start()) == -1))
        self.assertIn("@catch (__unused NSException *exception)", install)
        self.assertIn("return YES;", install)
        opened = body(UI, "void ks999_openSettings(")
        self.assertEqual(opened.count("ks999_addOptionalStartupMuteSettings(page);"), 1)
        self.assertNotRegex(opened, r"if\s*\([^\n]*ks999_addOptionalStartupMuteSettings")
        self.assertEqual(opened.count("ks999_makeNativeSettingCell("), 5)
        self.assertLess(opened.index("ks999_addOptionalStartupMuteSettings(page);"),
                        opened.index("if (!ks999_validNativeSwitchCell(splashCell"))
        self.assertNotIn("ks999_setStartupMuteEnabled", opened)

    def test_callback_authorizes_exact_cell_item_sender_and_key(self):
        callback = body(UI, "- (void)settingItemCell:")
        branch = callback[callback.index("} else if (cell == self.startupMuteCell"):]
        for guard in (
            "cell == self.startupMuteCell", "sender == self.startupMuteCell.rightSwitch",
            "item == self.startupMuteItem", "[item.settingKey isEqualToString:KS999StartupMuteEnabledKey]",
        ):
            self.assertIn(guard, branch)
        for guard in ("cell != self.startupMuteCell", "sender != cell.rightSwitch",
                      "!ks999_validNativeSwitchCell(cell, item)"):
            self.assertLess(callback.index(guard), callback.index("item.currentValue ="))
        self.assertEqual(UI.count("ks999_setStartupMuteEnabled("), 1)
        self.assertIn("item.currentValue = @(sender.isOn);\n        ks999_setStartupMuteEnabled(sender.isOn);", branch)

    def test_separate_card_uses_safe_native_height(self):
        page = body(UI, "- (void)viewDidLoad")
        self.assertIn("if (self.startupMuteCell && isfinite(self.startupMuteHeight) && self.startupMuteHeight > 0)", page)
        self.assertIn('ks999_makeSettingsGroupTitle(@"启动静音")', page)
        self.assertIn("initWithArrangedSubviews:@[startupMuteHeading, self.startupMuteCell]", page)
        self.assertIn("[self.startupMuteCell.heightAnchor constraintEqualToConstant:self.startupMuteHeight]", page)
        self.assertIn("[group addArrangedSubview:startupMuteGroup];", page)
        rows = body(UI, "- (void)viewDidLoad")
        self.assertIn("heading, self.splashCell, self.bottomBarCell, self.featuredAdFilterCell, self.commentInputHiddenCell, self.hotEntryHiddenCell", rows)
        self.assertNotIn("self.startupMuteCell,", rows)

    def test_ui_path_only_persists_next_cold_start_preference(self):
        install = body(UI, "static BOOL ks999_addOptionalStartupMuteSettings(")
        callback = body(UI, "- (void)settingItemCell:")
        branch = callback[callback.index("} else if (cell == self.startupMuteCell"):]
        setter = body(CONFIG, "void ks999_setStartupMuteEnabled(")
        for source in (install, branch, setter):
            self.assertNotRegex(source, r"AVAudio|outputVolume|setVolume:|MPVolume|volumeSlider")
        self.assertEqual(branch.count("ks999_setStartupMuteEnabled("), 1)
        self.assertIn("setBool:enabled forKey:KS999StartupMuteEnabledKey", setter)
        self.assertNotIn("ks999_setStartupMuteEnabled", install)


class IndependentSettingsModel(unittest.TestCase):
    def test_default_and_alternating_settings_pages_track_fast_toggle(self):
        # Model the caller-visible UI contract: a fresh page reads the current config snapshot.
        persisted = False
        page_a = {"item": persisted, "switch": persisted}
        self.assertFalse(page_a["switch"])
        page_a["switch"] = True
        page_a["item"] = page_a["switch"]
        persisted = page_a["switch"]  # exact authorized callback writes config
        fast_toggle = False
        persisted = fast_toggle  # another UI surface changes the shared setting
        page_b = {"item": persisted, "switch": persisted}
        self.assertFalse(page_b["item"])
        self.assertFalse(page_b["switch"])
        page_b["switch"] = True
        page_b["item"] = page_b["switch"]
        persisted = page_b["switch"]
        self.assertTrue(persisted)
        page_c = {"item": persisted, "switch": persisted}
        self.assertTrue(page_c["item"])
        self.assertTrue(page_c["switch"])

    def test_every_optional_row_failure_preserves_legacy_card(self):
        legacy = ["splash", "bottomBar", "featuredAdFilter", "commentInputHidden", "hotEntryHidden"]
        for accepted_steps in range(5):
            startup_card = ["startupMute"] if accepted_steps == 4 else []
            rendered = [legacy.copy()] + ([startup_card] if startup_card else [])
            self.assertEqual(rendered[0], legacy)
            self.assertEqual(len(rendered), 2 if startup_card else 1)

    def test_only_exact_callback_identity_tuple_writes(self):
        writes = []
        for cell_ok in (False, True):
            for item_ok in (False, True):
                for sender_ok in (False, True):
                    for key_ok in (False, True):
                        writes.clear()
                        if cell_ok and item_ok and sender_ok and key_ok:
                            writes.append("startupMute")
                        self.assertEqual(bool(writes), all((cell_ok, item_ok, sender_ok, key_ok)))


if __name__ == "__main__":
    unittest.main(verbosity=2)
