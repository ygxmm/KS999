#!/usr/bin/env python3
"""Integration source contracts only; no UIKit execution or runtime hiding claim."""
from pathlib import Path
import re,unittest
P=Path(__file__).resolve().parents[1]
def contents(d,exts):
    return '\n'.join(p.read_text() for p in (P/d).iterdir() if p.is_file() and p.suffix in exts)
class Integration(unittest.TestCase):
    def test_old_auto_current_implementation_removed_from_build(self):
        for name in ('KS999HomeTopBar.h','KS999HomeTopBar.m'):
            self.assertFalse((P/'Sources'/name).exists())
        code=contents('Sources',{'.h','.m'})+contents('Hooks',{'.xm'})
        for token in ('ks999_installHomeTopBarHooks','ks999_refreshHomeTopBarForController',
                      'ks999_setHomeTopBarSimplifiedEnabled','ks999_isHomeTopBarSimplifiedEnabled',
                      'com.ygxmm.ks999.simplify_home_top_bar'):
            self.assertNotIn(token,code)
    def test_settings_new_files_are_in_existing_build_glob(self):
        self.assertIn('$(wildcard Hooks/*.xm Sources/*.m)',(P/'Makefile').read_text())
        for name in ('KS999HomeChannelPreferences','KS999HomeChannelDirectory','KS999HomeChannelSettingsController'):
            self.assertTrue((P/'Sources'/(name+'.m')).is_file())
            self.assertTrue((P/'Sources'/(name+'.h')).is_file())
        root=(P/'Sources/KS999SettingsController.m').read_text()
        self.assertIn('#import "KS999HomeChannelSettingsController.h"',root)
    def test_new_module_calls_exported_with_c_linkage(self):
        headers=contents('Sources',{'.h'})
        prefs=(P/'Sources/KS999HomeChannelPreferences.m').read_text()
        page=(P/'Sources/KS999HomeChannelSettingsController.m').read_text()
        for name in ['ks999_homeChannelCatalog','ks999_isHomeChannelHidden',
                     'ks999_setHomeChannelHidden','ks999_isHomeChannelSortHidden',
                     'ks999_setHomeChannelSortHidden','ks999_openHomeChannelSettings']:
            self.assertRegex(headers,r'FOUNDATION_EXPORT[^;]+\b'+name+r'\(')
            self.assertIn(name,prefs+page)
    def test_settings_candidate_does_not_register_unproven_pager_hook(self):
        prefs=(P/'Sources/KS999HomeChannelPreferences.m').read_text()
        page=(P/'Sources/KS999HomeChannelSettingsController.m').read_text()
        directory=(P/'Sources/KS999HomeChannelDirectory.m').read_text()
        for token in ('MSHookMessageEx','Interceptor','setChildrenConfig:',
                      'setContentOffset:','p_shouldBeginScrollGesture:'):
            self.assertNotIn(token,prefs+page+directory)
        # Directory getter chain now has read-only device evidence; no permanent
        # artificial empty switch. Keep per-instance runtime capability checks.
        self.assertNotIn('HCConfigTitlePathHasDeviceEvidence',directory)
        self.assertIn('class_getInstanceMethod(object_getClass(object), selector)',directory)
        self.assertIn('[children count] < 1',directory)
        self.assertIn('[children count] > 32',directory)
        self.assertIn('childPage != itemPage',directory)
        self.assertIn('HCObject(barConfig, @"title")',directory)
    def test_documentation_separates_source_from_device_acceptance(self):
        doc=(P/'README.md').read_text()
        for token in ('自定义隐藏','导航入口','至少保留一个频道',
                      '原生频道列表','完整目录','未编译','源码候选','保护检查未通过'):
            self.assertIn(token,doc)
        self.assertNotIn('运行消费尚未接入',doc)
        self.assertNotIn('排序按钮隐藏尚未接入',doc)

    def test_optional_runtime_and_sort_install_before_legacy_settings_gate(self):
        main=(P/'Hooks/KS999Main.xm').read_text()
        start=main.index('static BOOL ks999_installHooks(void)')
        gate=main.index('if (!ks999_nativeSettingsAvailable()) return NO;',start)
        for call in ('ks999_installHomeChannelHooks();','ks999_installHomeChannelSortHooks();'):
            self.assertEqual(main.count(call),1)
            self.assertLess(main.index(call,start),gate)
        final=main[main.index('return installedHotEntry',gate):]
        self.assertNotIn('return ks999_installHomeChannel',final)

    def test_existing_stable_callbacks_only_one_refresh_each(self):
        hooks=(P/'Hooks/KS999ViewportHooks.xm').read_text()
        for name in ('p_finishedSwitchVCTransitionWithSelectedIndex:', 'viewDidAppear:', 'viewDidLayoutSubviews'):
            start=hooks.index('- (void)'+name)
            block=hooks[start:hooks.index('\n}',start)]
            self.assertEqual(block.count('%orig'),1)
            self.assertEqual(block.count('ks999_refreshHomeChannelsForController(self);'),1)
        self.assertEqual(hooks.count('ks999_refreshHomeChannelsForController(self);'),3)

    def test_runtime_full_directory_and_no_global_swipe_veto(self):
        runtime=(P/'Sources/KS999HomeChannelRuntime.m').read_text()
        directory=(P/'Sources/KS999HomeChannelDirectory.m').read_text()
        sort=(P/'Sources/KS999HomeChannelSort.m').read_text()
        self.assertEqual(runtime.count('MSHookMessageEx('),2)
        self.assertEqual(sort.count('MSHookMessageEx('),3)
        self.assertEqual(runtime.count('ks999_homeChannelPlan('),1)
        self.assertNotIn('ks999_homeChannelCatalog(',runtime)
        self.assertIn('ks999_homeChannelRuntimeCatalog(box, currentConfig)',directory)
        self.assertIn('if (managed != nil)',directory)
        self.assertNotIn('managed.count',directory)
        for token in ('p_shouldBeginScrollGesture:', 'gestureRecognizerShouldBegin:', 'setScrollEnabled:',
                      'setContentOffset:', 'KSCubeTreeConfigration'):
            self.assertNotIn(token,runtime+sort)
        self.assertIn('RPut(s, s.full)',runtime)
        for name in ('KS999HomeChannelRuntime','KS999HomeChannelSort'):
            self.assertTrue((P/'Sources'/(name+'.m')).is_file())
            h=(P/'Sources'/(name+'.h')).read_text()
            self.assertIn('FOUNDATION_EXPORT',h)
            self.assertIn('#import "'+name+'.h"',(P/'Hooks/KS999Main.xm').read_text())
if __name__=='__main__':unittest.main()
