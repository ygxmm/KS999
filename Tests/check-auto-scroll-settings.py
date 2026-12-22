#!/usr/bin/env python3
"""UI/loader/permission source contracts + host production C policy coverage.

Permission hook bodies are lowered to C with a stub %orig for their truth table;
Logos dispatch, Objective-C/ARC/exceptions and device lifecycle are not executed.
"""
from pathlib import Path
import os
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
UI = (ROOT / "Sources/KS999SettingsController.m").read_text()
CONFIG = (ROOT / "Sources/KS999Config.m").read_text()
CONFIG_H = (ROOT / "Sources/KS999Config.h").read_text()
HOOK = (ROOT / "Hooks/KS999AutoScrollNextHooks.xm").read_text()
POLICY = (ROOT / "Headers/KS999AutoScrollNextPolicy.h").read_text()
MAIN = (ROOT / "Hooks/KS999Main.xm").read_text()
KEY = "KS999AutoScrollNextEnabledKey"
TITLE = "自动滑动（自动切换下一条）"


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


class AutoScrollSettingsContracts(unittest.TestCase):
    def test_unique_default_off_config_and_defaults_persist_only_on_set(self):
        self.assertEqual(CONFIG.count(f"NSString *const {KEY} ="), 1)
        self.assertEqual(CONFIG.count('"com.ygxmm.ks999.auto_scroll_next"'), 1)
        self.assertRegex(CONFIG, r"static atomic_bool ks999_autoScrollNextPreferenceCache;")
        self.assertIn(f"FOUNDATION_EXPORT NSString *const {KEY};", CONFIG_H)
        self.assertIn("FOUNDATION_EXPORT BOOL ks999_isAutoScrollNextEnabled(void);", CONFIG_H)
        self.assertIn("FOUNDATION_EXPORT void ks999_setAutoScrollNextEnabled(BOOL enabled);", CONFIG_H)
        load = body(CONFIG, "static void ks999_loadAutoScrollNextPreference(")
        getter = body(CONFIG, "BOOL ks999_isAutoScrollNextEnabled(")
        setter = body(CONFIG, "void ks999_setAutoScrollNextEnabled(")
        self.assertIn(f"boolForKey:{KEY}", load)
        self.assertIn("atomic_store(&ks999_autoScrollNextPreferenceCache, enabled)", load)
        self.assertIn("atomic_load(&ks999_autoScrollNextPreferenceCache)", getter)
        self.assertNotRegex(load + getter, r"setBool:|setObject:|registerDefaults|ks999_setAutoScrollNextEnabled")
        persist = setter.index(f"setBool:enabled forKey:{KEY}")
        publish = setter.index("atomic_store(&ks999_autoScrollNextPreferenceCache, enabled)")
        self.assertLess(persist, publish)
        self.assertNotIn("KS999StartupMuteEnabledKey", load + getter + setter)

    def test_optional_switch_factory_reads_state_and_fails_closed_locally(self):
        install = body(UI, "static BOOL ks999_addOptionalAutoScrollNextSettings(")
        for contract in (
            "!NSThread.isMainThread || !page",
            f'ks999_makeNativeSetting(@"{TITLE}",',
            f"{KEY}, YES)",
            f"![item.settingKey isEqualToString:{KEY}]",
            "item.currentValue = @(ks999_isAutoScrollNextEnabled());",
            "item.firstInCard = YES;", "item.lastInCard = YES;", "item.cardShowsSeparator = NO;",
            "ks999_makeNativeSettingCell(item, nil)", "!ks999_validNativeSwitchCell(cell, item)",
            "!isfinite(height) || height <= 0", "cell.delegate = page;",
            "page.autoScrollNextItem = item;", "page.autoScrollNextCell = cell;",
            "page.autoScrollNextHeight = height;", "@catch (__unused NSException *exception)", "return NO;",
            "com.ygxmm.ks999.auto-scroll-next-switch",
        ):
            self.assertIn(contract, install)
        publication = install.index("page.autoScrollNextItem = item;")
        self.assertLess(install.index("if (!isfinite(height) || height <= 0) return NO;"), publication)
        self.assertNotRegex(install[:publication], r"page\.autoScrollNext(?:Item|Cell|Height)\s*=")
        self.assertIn("不通过定时模拟滑动", install)
        self.assertNotRegex(install, r"AVPlayer|setAutoplay|setAutoPlay|dispatch_after|NSTimer")

    def test_callback_requires_exact_cell_switch_item_and_key(self):
        callback = body(UI, "- (void)settingItemCell:")
        branch = callback[callback.index("} else if (cell == self.autoScrollNextCell"):]
        for identity in (
            "cell == self.autoScrollNextCell",
            "sender == self.autoScrollNextCell.rightSwitch",
            "item == self.autoScrollNextItem",
            f"[item.settingKey isEqualToString:{KEY}]",
        ):
            self.assertIn(identity, branch)
        for guard in (
            "cell != self.autoScrollNextCell", "sender != cell.rightSwitch",
            "!ks999_validNativeSwitchCell(cell, item)",
        ):
            self.assertLess(callback.index(guard), callback.index("item.currentValue ="))
        self.assertEqual(UI.count("ks999_setAutoScrollNextEnabled("), 1)
        self.assertIn("item.currentValue = @(sender.isOn);\n        ks999_setAutoScrollNextEnabled(sender.isOn);", branch)

    def test_separate_card_and_optional_page_entry_leave_legacy_card_unchanged(self):
        page = body(UI, "- (void)viewDidLoad")
        self.assertIn("if (self.autoScrollNextCell && isfinite(self.autoScrollNextHeight) && self.autoScrollNextHeight > 0)", page)
        self.assertIn('ks999_makeSettingsGroupTitle(@"自动滑动")', page)
        self.assertIn("initWithArrangedSubviews:@[autoScrollNextHeading, self.autoScrollNextCell]", page)
        self.assertIn("[self.autoScrollNextCell.heightAnchor constraintEqualToConstant:self.autoScrollNextHeight]", page)
        initial_rows = page[page.index("NSMutableArray<UIView *> *rows"):page.index("UIStackView *group")]
        self.assertNotIn("self.autoScrollNextCell", initial_rows)
        self.assertIn("heading, self.splashCell, self.bottomBarCell, self.featuredAdFilterCell, self.commentInputHiddenCell, self.hotEntryHiddenCell", initial_rows)
        opened = body(UI, "void ks999_openSettings(")
        self.assertEqual(opened.count("ks999_addOptionalAutoScrollNextSettings(page);"), 1)
        self.assertNotRegex(opened, r"if\s*\([^\n]*ks999_addOptionalAutoScrollNextSettings")
        self.assertLess(opened.index("ks999_addOptionalAutoScrollNextSettings(page);"),
                        opened.index("KSSettingItemCell *splashCell"))
        self.assertEqual(opened.count("ks999_makeNativeSettingCell("), 5)
        self.assertNotIn("ks999_setAutoScrollNextEnabled", opened)

    def test_native_component_loader_is_the_only_assembly_owner(self):
        loader = body(HOOK, "- (void)loadComponents:(id)items")
        self.assertEqual(loader.count("%orig"), 1)
        self.assertIn("%orig(nativeItems);", loader)
        self.assertLess(loader.index("ks999_autoScrollNextPrepareComponents("), loader.index("%orig"))
        self.assertNotIn("ks999_autoScrollNextSyncAdopted(", HOOK)
        self.assertNotRegex(HOOK, r"ModuleInitializer|createModulesWithContext:|createDelayModules|createLazyLoadedModules")
        self.assertIn("%hook KS999KwaiAutoScrollNextComponentManager", HOOK)
        self.assertIn('BOOL ks999_installAutoScrollNextHooks(void);', MAIN)
        install = body(HOOK, "BOOL ks999_installAutoScrollNextHooks(")
        self.assertIn("%init(KS999AutoScrollNextEntry,", install)
        self.assertIn("KS999KwaiAutoScrollNextComponentManager = componentManagerClass", install)

    def test_production_descriptor_assembly_and_copy_only_on_change(self):
        prepare = body(HOOK, "static id ks999_autoScrollNextPrepareComponents(")
        for contract in (
            "!NSThread.isMainThread", "ks999_autoScrollNextAssemblyShouldInspect(",
            "ks999_autoScrollNextAssemblyPolicy(", "ks999_autoScrollNextAssemblyKeepItem(",
            "ks999_autoScrollNextAssemblyBegin(", "binding.moduleContext != moduleContext",
            "nativeOwner != owner", "isKindOfClass:ks999_autoScrollNextControllerClass",
            "isKindOfClass:ks999_autoScrollNextComponentManagerClass",
            "isKindOfClass:[NSArray class]", "ks999_autoScrollNextReadCollections(",
            "ks999_autoScrollNextTargetInCollection(components)",
            "ks999_autoScrollNextTargetInCollection(services.allValues)",
            "ks999_autoScrollNextItemClass", 'sel_registerName("itemWithClass:")',
            "ks999_autoScrollNextModuleClass", "plan.appendTarget", "[items mutableCopy]",
            "removeObjectAtIndex:", "[result addObject:descriptor]", "return result ?: items;",
        ):
            self.assertIn(contract, prepare)
        self.assertLess(prepare.index("ks999_autoScrollNextAssemblyShouldInspect("),
                        prepare.index("ks999_autoScrollNextReadCollections("))
        self.assertIn("if (!result) result = [items mutableCopy];", prepare)
        # The inherited ctor ABI is READ at installation; it is never invoked
        # here. Only native loadComponents: may construct/register the module.
        without_ctor_gate = HOOK.replace('sel_registerName("initWithComponentInitiateContext:")', '')
        self.assertNotRegex(without_ctor_gate, r"initWithContext:|initWithComponentInitiateContext:|modDealloc|CFBridgingRetain")
        self.assertEqual(prepare.count('sel_registerName("itemWithClass:")'), 1)
        append = body(prepare, "if (plan.appendTarget)")
        self.assertIn('sel_registerName("itemWithClass:")', append)
        self.assertIn("[result addObject:descriptor];", append)
        self.assertNotRegex(HOOK, r"setHasInited:|setComponent:|findService:|loadComponentForSerivceProtocol:")
        self.assertNotIn("BlockedUnverifiedAssembly", POLICY)
        self.assertNotIn("BLOCKED", HOOK)

    def test_real_consumed_decision_not_prompt_flags(self):
        gate = body(HOOK, 'static BOOL ks999_installAutoScrollNextMethodGate(')
        for selector, abi in [('needSwitchNext', 'B16@0:8'), ('enableSwitchNextWithFeed:', 'B24@0:8@16'),
                              ('cancelAutoSwitchNext','v16@0:8'), ('cancelOpenAutoPlayNext','v16@0:8'),
                              ('resetFeed:', 'v24@0:8@16')]:
            self.assertIn(f'tips, sel_registerName("{selector}"), NO, "{abi}"', gate)
        for selector in ('manager','currentFeed','isPlay','isEnterBackground','inCleanScreenMode',
                         'checkAutoPlayEnable','feed','delegate'):
            self.assertIn('@selector(' + selector + ')', gate)
        self.assertIn('KS999KwaiNextTips = ks999_autoScrollNextTipsClass', HOOK)
        self.assertNotRegex(HOOK, r'setNeedSwitchNext|[sS]etEnableSwitchNext|[sS]etEnableOpenAutoPlayNext|enableOpenAutoPlayNext|SyncNativeModule|AutoScrollNextBinding|updateWithFeed:|setAutoPlayStatus:')
        self.assertNotRegex(HOOK, r'NSUserDefaults|KSGRMAutoPlayManager|setAutoPlay:|setOutputVolume:|setSystemVolume:|NSTimer|dispatch_after|performSelector:withObject:afterDelay|setContentOffset:|scrollRectToVisible:|panGesture|swipeGesture')

    def test_single_thread_call_scope_and_exact_origin(self):
        self.assertIn('static __thread KS999NextRequest ks999_nextRequest;', HOOK)
        query = body(HOOK, '- (BOOL)enableSwitchNextWithFeed:')
        self.assertEqual(query.count('%orig'), 1)
        self.assertLess(query.index('ks999_nextBegin('),query.index('return %orig(feed);'))
        self.assertLess(query.index('return %orig(feed);'),query.index('@finally'))
        self.assertLess(query.index('@finally'),query.index('ks999_nextRequest = saved;'))
        self.assertIn('NSThread.isMainThread',query)
        self.assertNotIn('@catch',query)
        getter = body(HOOK, '- (BOOL)needSwitchNext')
        self.assertEqual(getter.count('%orig'), 1)
        self.assertLess(getter.index('ks999_nextTake('),getter.index('BOOL native = %orig;'))
        self.assertIn('return native || (requested && ks999_nextOffer((id)self, requested));', getter)
        offer = body(HOOK, 'static BOOL ks999_nextOffer(')
        for marker in ['[owner delegate]', '[module manager]', '[owner feed]', '[module currentFeed]',
                       'ks999_nextMatches(', 'ks999_nextCanOffer(', 'ks999_nextCancelledID(owner)',
                       '[module isPlay]', '[module isEnterBackground]', '[module inCleanScreenMode]',
                       '[module checkAutoPlayEnable]', 'ks999_nextFeedID(bound)', '@catch']:
            self.assertIn(marker, offer)
        identity = body(HOOK,'static NSString *ks999_nextFeedID(')
        self.assertIn('"feedIdString"',identity)
        self.assertIn('isKindOfClass:[NSString class]',identity)
        self.assertIn('length]',identity)
        self.assertIn('"@16@0:8"',body(HOOK,'static BOOL ks999_autoScrollNextReadObject('))

    def test_cancel_survives_same_work_and_invalid_resets(self):
        for name in ('cancelAutoSwitchNext','cancelOpenAutoPlayNext'):
            cancel=body(HOOK,'- (void)'+name)
            self.assertEqual(cancel.count('%orig'),1)
            self.assertLess(cancel.index('ks999_nextCancel('),cancel.index('%orig;'))
        reset=body(HOOK,'- (void)resetFeed:')
        self.assertEqual(reset.count('%orig'),1)
        self.assertLess(reset.index('%orig(feed);'),reset.index('ks999_nextDidReset('))
        clear=body(HOOK,'static void ks999_nextDidReset(')
        for marker in ('ks999_nextCancelledID(owner) != token','[owner feed] != feed',
                       'ks999_nextClearCancel(', 'isEqualToString:next'):
            self.assertIn(marker,clear)

    def test_native_video_auto_next_can_land_on_live_preview(self):
        self.assertNotIn('%hook KS999KwaiNextScroll', HOOK)
        self.assertNotIn('%hook KS999KwaiNextController', HOOK)
        self.assertNotIn('static long long ks999_nextIndex(', HOOK)
        self.assertNotIn('ks999_nextDestination(', HOOK)
        self.assertNotIn('scrollToNextItemWithAnimated:YES ignoreLiveFeed:YES autoPlay:YES', HOOK)
        live = body(HOOK, 'static long long ks999_nextLiveDestination(')
        for marker in ('expectedItem', 'expectedFeed', 'state.data', 'state.index', 'state.count',
                       '[owner dataSource] != data', '[data currentIndex] != state.index',
                       '[data itemsCount] != state.count',
                       'ks999_nextLivePreviewDisposition(state, NULL)',
                       '[(id<KS999NextLiveItemAccess>)expectedItem isModeTypePreview]'):
            self.assertIn(marker, live)
        self.assertIn('state.liveID', HOOK)
        self.assertIn('scrollToIndex:animated:reason:', body(HOOK, 'static void ks999_installNextLiveIfAvailable('))
        self.assertIn('ks999_nextLiveTimerDisposition(', POLICY)

    def test_live_preview_has_ten_second_foreground_timer_and_cancels_on_exit(self):
        start = body(HOOK, 'static void ks999_nextStartLivePreviewTimer(')
        stop = body(HOOK, 'static void ks999_nextStopLivePreviewTimer(')
        current = body(HOOK, 'static NSInteger ks999_nextLivePreviewDisposition(')
        for marker in ('state.liveID', 'table.tracking', 'table.dragging', 'table.decelerating',
                       'currentItem] != item', 'return 0', 'return 1',
                       'ks999_nextLiveStreamID(state.feed)',
                       'isModeTypePreview', 'isDetailLive'):
            self.assertIn(marker, current)
        for marker in ('KS999NextLivePreviewSkipDelaySeconds', 'dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER',
                        'dispatch_source_set_timer', 'NSEC_PER_SEC', 'ks999_nextLiveSkipTick',
                        'UIApplication.sharedApplication.applicationState', 'UIApplicationStateActive',
                        'ks999_nextLivePreviewDisposition(current, &table)', 'pendingTicks',
                        'ks999_nextLiveDestination(current, heldItem, heldFeed)',
                        '[heldOwner scrollToIndex:destination animated:YES reason:nil]',
                        'ks999_nextStopLivePreviewTimer', 'ownsPending', '&ks999_nextLivePreviewPendingKey', '@finally'):
            self.assertIn(marker, start)
        for marker in ('grootControllerContext', 'feedLiveViewController', 'liveFeed',
                       'ks999_nextLiveStreamID(state.feed)',
                       'isModeTypePreview', 'isDetailLive', 'isSmallScreenBrowsing',
                       'itemDelegate', 'currentItem'):
            self.assertIn(marker, current)
        self.assertNotIn('showingItem', current)
        self.assertNotIn('[owner currentItem] != liveItem', start)
        schedule = body(HOOK, 'static void ks999_nextScheduleLivePreviewStart(')
        for marker in ('ks999_nextLivePreviewShouldScheduleStart(', 'ks999_nextLivePreviewPendingKey',
                       'dispatch_async(dispatch_get_main_queue()', '[currentOwner currentItem] == currentItem',
                       'ks999_nextStartLivePreviewTimer(currentItem)'):
            self.assertIn(marker, schedule)
        live = HOOK[HOOK.index('%hook KS999KwaiNextLiveItem'):HOOK.index('static void ks999_installNextLiveIfAvailable(')]
        mode_hook = live[live.index('- (BOOL)isModeTypePreview {'):]
        self.assertIn('else ks999_nextScheduleLivePreviewStart((id)self);', mode_hook)
        self.assertIn('ks999_nextLivePreviewPendingKey', stop)
        self.assertIn('ks999_nextLiveTimerDisposition', POLICY)
        self.assertIn('pendingTicks', start)
        self.assertIn('dispatch_source_cancel(timer)', stop)
        for selector in ('didAppearViewItem:', 'didDisappearViewItem:', 'containerItemDidStartPlay:', 'prepareForReuse', 'isModeTypePreview'):
            self.assertIn('- (', live)
            self.assertIn(selector, live)
        self.assertIn('ks999_nextLivePreviewStateKey', HOOK)
        self.assertEqual(re.findall(r"^-\s*\([^)]*\)\s*(\w+)", live, re.MULTILINE),
                         ['didAppearViewItem', 'didDisappearViewItem', 'containerItemDidStartPlay', 'prepareForReuse', 'isModeTypePreview'])
        self.assertIn('KS999NextLivePreviewSkipDelaySeconds', POLICY)
        gate = body(HOOK, 'static void ks999_installNextLiveIfAvailable(')
        for marker in ('"KSSLiveSlideViewItem"', '"KSTEmbedLiveViewController"',
                       'didAppearViewItem:', 'didDisappearViewItem:', 'containerItemDidStartPlay:', 'prepareForReuse',
                       'scrollToIndex:animated:reason:', 'KS999KwaiNextLiveItem = liveItem',
                       'ks999_nextLiveInstalled'):
            self.assertIn(marker, gate + HOOK)
        self.assertNotRegex(HOOK, r'NSTimer|dispatch_after\s*\(|performSelector:withObject:afterDelay')

    def test_live_hook_registration_retries_until_optional_framework_is_loaded(self):
        install = body(HOOK, 'BOOL ks999_installAutoScrollNextHooks(void)')
        self.assertIn('if (installed)', install)
        self.assertIn('ks999_installNextLiveIfAvailable();', install)
        self.assertIn('ks999_autoScrollNextLiveHooksReady', HOOK)
        main = body(MAIN, 'static BOOL ks999_installAutoScrollNextIfNeeded(void)')
        self.assertIn('else (void)ks999_installAutoScrollNextHooks();', main)
        self.assertIn('return installed && ks999_autoScrollNextLiveHooksReady();', main)

    def test_exception_containment_and_exactly_once_orig_are_source_contracts_only(self):
        loader = body(HOOK, "- (void)loadComponents:(id)items")
        # Catch applies ONLY to preparation. Native loader/init throws cannot be
        # converted to an old-array return: orig is outside that catch body.
        catch_end = loader.index("@try {\n        %orig(nativeItems);")
        self.assertIn("@catch (__unused NSException *exception)", loader[:catch_end])
        self.assertNotIn("@catch", loader[catch_end:])
        self.assertIn("nativeItems = items;", loader[:catch_end])
        self.assertIn("@finally", loader[catch_end:])
        self.assertIn("ks999_autoScrollNextFinishAssembly(binding, scope, ownsPending);", loader[catch_end:])

    def test_assembly_weak_identity_and_pending_are_published_before_orig(self):
        self.assertIn("KS999AutoScrollNextAssemblyState assembly;", HOOK)
        self.assertIn("@property (nonatomic, weak) id moduleContext;", HOOK)
        prepare = body(HOOK, "static id ks999_autoScrollNextPrepareComponents(")
        self.assertIn("objc_getAssociatedObject(moduleContext, &ks999_autoScrollNextAssemblyContextKey)", prepare)
        self.assertIn("&binding->assembly, &scope->pending, enabled, &plan", prepare)
        self.assertIn("*outBinding = binding;", prepare)
        self.assertIn("*outScope = scope;", prepare)
        self.assertLess(prepare.index("*outScope = scope;"),
                        prepare.index("ks999_autoScrollNextAssemblyBegin("))
        finish = body(HOOK, "static void ks999_autoScrollNextFinishAssembly(")
        self.assertIn("ks999_autoScrollNextAssemblyEnd(", finish)
        self.assertIn("ownsPending", finish)
        # Class-valued Item.cls is only a runtime-gated expectation; this check
        # is source/ABI coverage, NOT a claim that it was dynamically observed.
        descriptor = body(HOOK, "static BOOL ks999_autoScrollNextReadItemClass(")
        self.assertIn('"#16@0:8"', descriptor)
        self.assertIn("object_isClass", descriptor)
        collections = body(HOOK, "static BOOL ks999_autoScrollNextReadCollections(")
        self.assertIn('"components"', collections)
        self.assertIn('"serviceBus"', collections)
        self.assertIn('"allServicesDict"', collections)
        self.assertIn("isKindOfClass:[NSDictionary class]", collections)


class NormalScreenPermissionGateContracts(unittest.TestCase):
    targets = (
        ("KSTabBarNewSlideFeedViewController", "KS999AutoScrollNextNormalVideoPage", "normalVideoClass"),
        ("KSAdTabBarFeedViewController", "KS999AutoScrollNextAdVideoPage", "adVideoClass"),
        ("KSAdPredictToNextActor", "KS999AutoScrollNextAdPredictActor", "adPredictActorClass"),
    )

    def permission_bodies(self):
        entry = HOOK[HOOK.index("%group KS999AutoScrollNextEntry"):
                     HOOK.index("static BOOL ks999_installAutoScrollNextMethodGate(")]
        methods = []
        for native_class, hook_alias, _ in self.targets:
            section = re.search(rf"%hook {hook_alias}\b([\s\S]*?)%end", entry)
            self.assertIsNotNone(section, f"missing permission hook for {native_class}")
            methods.append(body(section.group(1), "- (BOOL)enableAutoPlayNextInNormalScreen"))
        return methods

    def test_all_three_permission_hooks_only_override_the_enabled_call(self):
        self.assertEqual(HOOK.count("- (BOOL)enableAutoPlayNextInNormalScreen"), 3)
        for method in self.permission_bodies():
            self.assertEqual(
                " ".join(method.split()),
                "if (ks999_isAutoScrollNextEnabled()) return YES; return %orig;",
            )
        # Keep every downstream native eligibility/next decision and all globals.
        self.assertNotRegex(
            HOOK,
            r"p_tryAutoPlayNext|shouldAutoPlayNext|slideToNextItem|KSSlideFeedBrowsingConfig|NSUserDefaults",
        )
        self.assertNotRegex(
            HOOK,
            r"\b(?:setAutoPlay|setAutoplay|setSystemVolume|setOutputVolume)\s*:|"
            r"NSTimer|dispatch_after|setContentOffset:|scrollRectToVisible:",
        )
        entry = HOOK[HOOK.index('%group KS999AutoScrollNextEntry'):]
        selectors = re.findall(r"^-\s*\(\w+\)\s*(\w+)", entry, re.MULTILINE)
        self.assertEqual(len(selectors), 9)
        self.assertEqual(set(selectors), {
            "loadComponents", "enableSwitchNextWithFeed", "needSwitchNext",
            "cancelAutoSwitchNext", "cancelOpenAutoPlayNext", "resetFeed",
            "enableAutoPlayNextInNormalScreen",
        })

    def test_three_class_abis_are_mandatory_before_the_single_group_init(self):
        gate = body(HOOK, "static BOOL ks999_installAutoScrollNextMethodGate(")
        install = body(HOOK, "BOOL ks999_installAutoScrollNextHooks(")
        self.assertEqual(install.count("%init("), 1)
        self.assertEqual(install.count("ks999_installNextLiveIfAvailable();"), 2)
        preflight, registration = install.split("%init(KS999AutoScrollNextEntry,", 1)
        for native_class, hook_alias, variable in self.targets:
            with self.subTest(native_class=native_class):
                self.assertIn(f'Class {variable} = objc_lookUpClass("{native_class}");', preflight)
                self.assertRegex(gate, rf"!{variable}\b")
                self.assertRegex(
                    gate,
                    rf"ks999_autoScrollNextHasEncoding\(\s*{variable},\s*"
                    r'sel_registerName\("enableAutoPlayNextInNormalScreen"\),\s*NO,\s*"B16@0:8"\)',
                )
                self.assertIn(f"{hook_alias} = {variable}", registration)
        self.assertRegex(
            preflight,
            r"if\s*\(!ks999_installAutoScrollNextMethodGate\(componentManagerClass,\s*moduleClass,\s*"
            r"normalVideoClass,\s*adVideoClass,\s*adPredictActorClass\)\)\s*return NO;",
        )

    def test_source_lowered_gate_truth_table_preserves_both_native_off_results(self):
        methods = self.permission_bodies()
        compiler = shutil.which(os.environ.get("CC", "cc"))
        self.assertIsNotNone(compiler, "a host C compiler is required for source-lowered gate coverage")
        # Execute the actual two-line hook bodies with ONLY %orig lowered to a
        # counted stub. This checks the branch, not Logos/runtime dispatch/ABI.
        source = """
#include <assert.h>
#include <stdbool.h>
#include <stdio.h>
typedef bool BOOL;
#define YES true
static BOOL enabled, nativeValue;
static unsigned origCalls;
static BOOL ks999_isAutoScrollNextEnabled(void) { return enabled; }
static BOOL native_permission(void) { ++origCalls; return nativeValue; }
"""
        source += "\n".join(
            f"static BOOL gate_{index}(void) {{" + method.replace("%orig", "native_permission()") + "}"
            for index, method in enumerate(methods)
        )
        source += "\nint main(void) {\n    BOOL (*gates[])(void) = {"
        source += ", ".join(f"gate_{index}" for index in range(len(methods)))
        source += """};
    unsigned cases = 0;
    for (unsigned i = 0; i < sizeof(gates) / sizeof(gates[0]); ++i) {
        for (unsigned on = 0; on < 2; ++on) {
            for (unsigned native = 0; native < 2; ++native) {
                enabled = on != 0;
                nativeValue = native != 0;
                origCalls = 0;
                assert(gates[i]() == (enabled || nativeValue));
                assert(origCalls == (enabled ? 0u : 1u));
                ++cases;
            }
        }
    }
    assert(cases == 12);
    puts("12 source-lowered permission truth-table cases passed");
    return 0;
}
"""
        workspace = Path("/var/minis/workspace")
        scratch = str(workspace) if workspace.is_dir() else None
        with tempfile.TemporaryDirectory(prefix="ks999-permission-", dir=scratch) as temp:
            c_path, executable = Path(temp) / "permission.c", str(Path(temp) / "permission")
            c_path.write_text(source)
            compiled = subprocess.run([
                compiler, "-std=c11", "-Wall", "-Wextra", "-Werror", "-pedantic",
                str(c_path), "-o", executable,
            ], text=True, capture_output=True)
            self.assertEqual(compiled.returncode, 0, compiled.stdout + compiled.stderr)
            result = subprocess.run([executable], text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("12 source-lowered permission truth-table cases passed", result.stdout)


class ProductionPolicyBehavior(unittest.TestCase):
    def test_host_executes_the_same_c_policy_used_by_hook(self):
        compiler = shutil.which(os.environ.get("CC", "cc"))
        self.assertIsNotNone(compiler, "a host C compiler is required for production-policy coverage")
        workspace = Path("/var/minis/workspace")
        scratch = str(workspace) if workspace.is_dir() else None
        with tempfile.TemporaryDirectory(prefix="ks999-auto-next-", dir=scratch) as temp:
            executable = str(Path(temp) / "policy")
            compiled = subprocess.run([
                compiler, "-std=c11", "-Wall", "-Wextra", "-Werror", "-pedantic",
                "-I" + str(ROOT / "Headers"), str(ROOT / "Tests/auto-scroll-next-policy.c"),
                "-o", executable,
            ], text=True, capture_output=True)
            self.assertEqual(compiled.returncode, 0, compiled.stdout + compiled.stderr)
            result = subprocess.run([executable], text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertEqual(len(re.findall(r"^PASS ", result.stdout, re.MULTILINE)), 27)
            self.assertIn("27 production-policy cases passed (15 live/decision + 12 assembly)", result.stdout)

    def test_native_failure_cleanup_has_real_production_policy_coverage(self):
        # The host test above calls the SAME begin/end/decision helpers as the
        # hook. Objective-C throw propagation itself is source-only, not skipped
        # or represented as a successful device/ARC lifecycle experiment.
        cases = (ROOT / "Tests/auto-scroll-next-policy.c").read_text()
        for name in (
            "reservation_cleanup_is_safe_after_native_failure",
            "reservation_cleanup_is_safe_after_preparation_failure",
            "reentrant_pending_filters_before_tail_adoption",
            "adopted_target_blocks_regular_delay_lazy_descriptors",
        ):
            self.assertIn("RUN(" + name + ");", cases)
        self.assertNotRegex(POLICY, r"BlockedUnverifiedAssembly|\bBLOCKED\b")


if __name__ == "__main__":
    unittest.main(verbosity=2)
