#!/usr/bin/env python3
"""Source contracts + independent Python permission models; NEVER executes UIKit/Logos.
Usage: python3 -B Tests/check-hot-entry.py [source-root] [--source-only|--model-only]
"""
from pathlib import Path
import re
import sys
import unittest
import weakref

ROOT = Path(__file__).resolve().parents[1]
if len(sys.argv) > 1 and not sys.argv[1].startswith('-'):
    ROOT = Path(sys.argv.pop(1)).resolve()
SOURCE_ONLY = '--source-only' in sys.argv
MODEL_ONLY = '--model-only' in sys.argv
sys.argv = [x for x in sys.argv if x not in ('--source-only', '--model-only')]

def read(name):
    path = ROOT / name
    return path.read_text() if path.is_file() else ''

MODULE = read('Sources/KS999HotEntry.m')
HOOK = read('Hooks/KS999HotEntryHooks.xm')
HEADER = read('Sources/KS999HotEntry.h')
NATIVE = read('Headers/KS999HotEntryNative.h')
MAIN = read('Hooks/KS999Main.xm')
CONFIG = read('Sources/KS999Config.m')
SETTINGS = read('Sources/KS999SettingsController.m')

def body(text, signature):
    start = text.index('{', text.index(signature))
    depth = 0
    for token in re.finditer(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/|[{}]', text[start:]):
        if token.group() == '{':
            depth += 1
        elif token.group() == '}':
            depth -= 1
            if depth == 0:
                return text[start + 1:start + token.start()]
    raise AssertionError(signature)

@unittest.skipIf(MODEL_ONLY, 'source suite disabled explicitly')
class HotEntrySourceContracts(unittest.TestCase):
    def test_exact_new_files_and_c_compatible_entry(self):
        for value in (MODULE, HOOK, HEADER, NATIVE):
            self.assertTrue(value, 'hot-entry source module missing')
        for token in ('#ifdef __OBJC__', '#else', '#include <stdbool.h>', 'extern bool ks999_installHotEntryHooks(void);'):
            self.assertIn(token, HEADER)
        for prop in ('feed;', 'photoMeta;', 'bottomEntryInfo;', 'bottomBizType;', 'modelListener;', 'elementModel;', 'providers;', '- (void)reloadData;'):
            self.assertIn(prop, NATIVE)

    def test_one_hook_orig_once_then_single_helper(self):
        self.assertEqual(re.findall(r'^%hook (\w+)', HOOK, re.M), ['KS999HotEntryProvider'])
        self.assertEqual(re.findall(r'^- \(id\)(\w+)', HOOK, re.M), ['getModel'])
        self.assertEqual(HOOK.count('%orig'), 1)
        self.assertIn('id originalModel = %orig;', HOOK)
        self.assertIn('return ks999_filterHotEntryModel(self, originalModel);', HOOK)
        self.assertIn('KS999HotEntryOptional', HOOK)
        self.assertIn('ks999_hotEntryMethodMatches(', HOOK)
        self.assertEqual(MAIN.count('ks999_installHotEntryHooks();'), 2)
        install = body(MAIN, 'static BOOL ks999_installHooks(void)')
        self.assertLess(install.index('ks999_installHotEntryHooks();'), install.index('ks999_nativeSettingsAvailable()'))
        self.assertNotIn('if (!installedHotEntry)', install)
        self.assertIn('$(wildcard Hooks/*.xm Sources/*.m)', read('Makefile'))

    def test_strict_actual_method_abi_not_just_responds(self):
        for token in ('method_getNumberOfArguments(method) != 2', 'method_getReturnType(',
                      'method_getArgumentType(method, 0', 'method_getArgumentType(method, 1',
                      'strcmp(result, returnType) == 0', 'strcmp(selfType, @encode(id)) == 0',
                      'strcmp(commandType, @encode(SEL)) == 0', 'object_getClass(object)',
                      '@encode(long long)', '@encode(void)'):
            self.assertIn(token, MODULE)
        self.assertNotIn('respondsToSelector:', MODULE + HOOK)

    def test_current_source_four_and_current_model_only(self):
        f = body(MODULE, 'id ks999_filterHotEntryModel(')
        for token in ('!NSThread.isMainThread', '!ks999_isHotEntryHiddenEnabled() || !originalModel',
                      '@"KSSlideBottomCommonEntryModel"', '@selector(elementModel)) != originalModel',
                      '!ks999_hotEntryCurrentGroup(provider)', '@"KSFeed"', '@"KSPhotoMeta"',
                      '@"KSBottomEntryInfo"', '@selector(feed)', '@selector(photoMeta)',
                      '@selector(bottomEntryInfo)', 'sourceType != 4', '@catch', 'return originalModel;'):
            self.assertIn(token, f)
        self.assertEqual(f.count('return nil;'), 1)
        self.assertEqual(f.count('objc_msgSend)(info, @selector(bottomBizType))'), 2)
        self.assertIn('objc_msgSend)(info, @selector(bottomBizType)) != 4', f)
        self.assertNotIn('reloadData', f)
        self.assertNotIn('ks999_refreshHotEntryGroups(', f)

    def test_weak_current_owner_membership_dedup_native_reload(self):
        for token in ('[NSHashTable weakObjectsHashTable]', '@"KSSlideGroup"',
                      '@selector(modelListener)', '@selector(providers)',
                      '[providers isKindOfClass:NSArray.class]', 'indexOfObjectIdenticalTo:provider',
                      '@selector(reloadData), @encode(void)', 'NSPointerFunctionsObjectPointerPersonality',
                      '[groups containsObject:group]', '[groups addObject:group]',
                      'if (!NSThread.isMainThread) return;', 'ks999_hotEntryRefreshPending = YES;',
                      'if (ks999_hotEntryRefreshing) return;',
                      'pass < 2 && ks999_hotEntryRefreshPending', 'ks999_hotEntryRefreshPending = NO;',
                      '@finally', 'ks999_hotEntryRefreshing = NO;'):
            self.assertIn(token, MODULE)
        self.assertEqual(MODULE.count('objc_msgSend)(group, @selector(reloadData))'), 1)
        refresh = body(MODULE, 'void ks999_refreshHotEntryGroups(')
        self.assertNotIn('ks999_isHotEntryHiddenEnabled', refresh)  # off also rebuilds natively

    def test_no_geometry_business_state_or_page_gate(self):
        code = re.sub(r'//[^\n]*|/\*[\s\S]*?\*/', '', MODULE + HOOK)
        for token in ('frame', 'bounds', 'hidden', 'alpha', 'constraints', 'removeFromSuperview',
                      'setValue:', 'valueForKey:', 'dispatch_', 'NSTimer', 'isHotWord',
                      'RelatedSearches', 'rootselected', 'pageID', 'navigationController',
                      'KSSlideCommonBottomEntryView', 'setElementModel:', 'setFeed:'):
            self.assertNotIn(token, code)
        self.assertNotRegex(code, r'\.(?:feed|elementModel|bottomBizType)\s*=(?!=)')

    def test_independent_default_false_once_atomic(self):
        self.assertIn('KS999HotEntryHiddenKey = @"com.ygxmm.ks999.hide_hot_entry";', CONFIG)
        load = body(CONFIG, 'static void ks999_loadHotEntryHiddenPreference(')
        get = body(CONFIG, 'BOOL ks999_isHotEntryHiddenEnabled(')
        setter = body(CONFIG, 'void ks999_setHotEntryHiddenEnabled(')
        self.assertIn('dispatch_once(&ks999_hotEntryHiddenPreferenceOnce', load)
        self.assertIn('boolForKey:KS999HotEntryHiddenKey', load)
        self.assertIn('atomic_load(&ks999_hotEntryHiddenPreferenceCache)', get)
        self.assertLess(setter.index('setBool:enabled forKey:KS999HotEntryHiddenKey'), setter.index('atomic_store('))
        self.assertNotIn('setBool:', load + get)
        self.assertNotIn('registerDefaults', CONFIG + SETTINGS)

    def test_fifth_native_cell_identity_then_set_then_refresh(self):
        opening = body(SETTINGS, 'void ks999_openSettings(')
        change = body(SETTINGS, '- (void)settingItemCell:')
        self.assertEqual(opening.count('ks999_makeNativeSettingCell('), 5)
        self.assertIn('ks999_makeNativeSetting(@"隐藏热点横条", KS999HotEntryHiddenKey, YES)', opening)
        self.assertIn('hotEntryHiddenItem.lastInCard = YES;', opening)
        self.assertIn('hotEntryHiddenItem.cardShowsSeparator = NO;', opening)
        self.assertIn('commentInputHiddenItem.lastInCard = NO;', opening)
        for token in ('!ks999_validNativeSwitchCell(hotEntryHiddenCell, hotEntryHiddenItem)',
                      '!isfinite(hotEntryHiddenHeight) || hotEntryHiddenHeight <= 0',
                      'hotEntryHiddenCell.delegate = page;', 'hotEntryHiddenCell.rightSwitch.accessibilityLabel'):
            self.assertIn(token, opening)
        self.assertNotIn('ks999_setHotEntryHiddenEnabled(', opening)
        branch = change[change.index('} else if (cell == self.hotEntryHiddenCell'):]
        for token in ('sender == self.hotEntryHiddenCell.rightSwitch', '[item.settingKey isEqualToString:KS999HotEntryHiddenKey]'):
            self.assertLess(branch.index(token), branch.index('item.currentValue ='))
        self.assertLess(branch.index('ks999_setHotEntryHiddenEnabled(sender.isOn);'), branch.index('ks999_refreshHotEntryGroups();'))

# INDEPENDENT MODEL: Python objects/callbacks, not Objective-C execution or UIKit.
OBJECT_ABI = ('@', 2, '@', ':')
INTEGER_ABI = ('q', 2, '@', ':')
VOID_ABI = ('v', 2, '@', ':')

class Native:
    def __init__(self, kind, **values):
        self.kind, self.values, self.abis, self.callbacks = kind, values, {}, {}
        for name in values:
            self.abis[name] = INTEGER_ABI if name == 'bottomBizType' else OBJECT_ABI

    def call(self, name, abi):
        if self.abis.get(name) != abi:
            raise TypeError('incompatible ABI')
        callback = self.callbacks.get(name)
        if callback:
            callback()
        return self.values.get(name)

class Provider(Native):
    def __init__(self, kind='KSSlideBottomCommonEntryProvider'):
        info = Native('KSBottomEntryInfo', bottomBizType=4)
        meta = Native('KSPhotoMeta', bottomEntryInfo=info)
        feed = Native('KSFeed', photoMeta=meta)
        model = Native('KSSlideBottomCommonEntryModel')
        super().__init__(kind, feed=feed, elementModel=model, modelListener=None)
        self.abis['getModel'] = OBJECT_ABI
        self.native_calls = 0

    def original(self):
        self.native_calls += 1
        return self.values['elementModel']

    @property
    def info(self):
        return self.values['feed'].values['photoMeta'].values['bottomEntryInfo']

class Group(Native):
    def __init__(self, *providers, kind='KSSlideBindingGroup'):
        super().__init__(kind, providers=list(providers))
        self.abis['reloadData'] = VOID_ABI
        self.reloads, self.last, self.after_reload = 0, {}, None
        for provider in providers:
            provider.values['modelListener'] = self

    def reload(self, coordinator):
        self.call('reloadData', VOID_ABI)
        self.reloads += 1
        for provider in tuple(self.values['providers']):
            self.last[provider] = coordinator.hook(provider)
        if self.after_reload:
            self.after_reload(coordinator)

def current_group(provider):
    if provider.kind != 'KSSlideBottomCommonEntryProvider':
        return None
    group = provider.call('modelListener', OBJECT_ABI)
    if not group or group.kind not in ('KSSlideGroup', 'KSSlideBindingGroup'):
        return None
    if group.abis.get('reloadData') != VOID_ABI:
        return None
    providers = group.call('providers', OBJECT_ABI)
    if not isinstance(providers, list) or not any(x is provider for x in providers):
        return None
    return group if provider.call('modelListener', OBJECT_ABI) is group else None

class Coordinator:
    def __init__(self):
        self.enabled, self.main, self.refreshing, self.pending = False, True, False, False
        self.providers = weakref.WeakSet()

    def hook(self, provider):
        original = provider.original()  # always exactly once before filtering
        return self.filter(provider, original)

    def filter(self, provider, original):
        if not self.main:
            return original
        try:
            if provider.kind != 'KSSlideBottomCommonEntryProvider' or provider.abis.get('getModel') != OBJECT_ABI:
                return original
            self.providers.add(provider)
            if not self.enabled or original is None:
                return original
            if original.kind != 'KSSlideBottomCommonEntryModel' or provider.call('elementModel', OBJECT_ABI) is not original or not current_group(provider):
                return original
            feed = provider.call('feed', OBJECT_ABI)
            if not feed or feed.kind != 'KSFeed':
                return original
            meta = feed.call('photoMeta', OBJECT_ABI)
            if not meta or meta.kind != 'KSPhotoMeta':
                return original
            info = meta.call('bottomEntryInfo', OBJECT_ABI)
            if not info or info.kind != 'KSBottomEntryInfo':
                return original
            source = info.call('bottomBizType', INTEGER_ABI)
            if source != 4 or provider.call('feed', OBJECT_ABI) is not feed or feed.call('photoMeta', OBJECT_ABI) is not meta or meta.call('bottomEntryInfo', OBJECT_ABI) is not info or provider.call('elementModel', OBJECT_ABI) is not original:
                return original
            if info.call('bottomBizType', INTEGER_ABI) != 4:
                return original
            return None
        except Exception:
            return original

    def refresh(self):
        if not self.main:
            return
        self.pending = True
        if self.refreshing:
            return
        self.refreshing = True
        try:
            for _ in range(2):
                if not self.pending:
                    break
                self.pending = False
                seen = set()
                for provider in tuple(self.providers):
                    try:
                        group = current_group(provider)
                        if group is None or id(group) in seen:
                            continue
                        seen.add(id(group))
                        group.reload(self)
                    except Exception:
                        pass
        finally:
            self.refreshing = False

class LegacyDropCoordinator(Coordinator):
    """Reproduce discarded reentrant refresh, not the production implementation."""
    def refresh(self):
        if not self.main or self.refreshing:
            return
        self.refreshing = True
        try:
            seen = set()
            for provider in tuple(self.providers):
                group = current_group(provider)
                if group and id(group) not in seen:
                    seen.add(id(group))
                    group.reload(self)
        finally:
            self.refreshing = False

@unittest.skipIf(SOURCE_ONLY, 'independent model suite disabled explicitly')
class HotEntryIndependentModels(unittest.TestCase):
    def fixture(self, coordinator=None):
        c, p = coordinator or Coordinator(), Provider()
        g = Group(p)
        c.hook(p)  # discovery while preference is off
        return c, p, g

    def test_off_pointer_identity_and_native_once(self):
        c, p, _ = self.fixture()
        calls = p.native_calls
        self.assertIs(c.hook(p), p.values['elementModel'])
        self.assertEqual(p.native_calls, calls + 1)

    def test_source_four_only_native_once(self):
        c, p, _ = self.fixture()
        c.enabled = True
        calls = p.native_calls
        self.assertIsNone(c.hook(p))
        self.assertEqual(p.native_calls, calls + 1)

    def test_every_nonfour_including_unknown_14_38_survives(self):
        c, p, _ = self.fixture()
        c.enabled = True
        for source in (0, 1, 3, 5, 14, 38, -1, 999, None):
            with self.subTest(source=source):
                p.info.values['bottomBizType'] = source
                self.assertIs(c.hook(p), p.values['elementModel'])

    def test_missing_meta_nil_original_and_wrong_model(self):
        c, p, _ = self.fixture()
        c.enabled = True
        p.values['feed'].values['photoMeta'] = None
        self.assertIs(c.hook(p), p.values['elementModel'])
        p.values['elementModel'] = None
        self.assertIsNone(c.hook(p))
        p.values['elementModel'] = Native('UnknownModel')
        self.assertIs(c.hook(p), p.values['elementModel'])

    def test_offthread_and_getter_exception_fail_open(self):
        c, p, _ = self.fixture()
        c.enabled, c.main = True, False
        self.assertIs(c.hook(p), p.values['elementModel'])
        c.main = True
        def throws():
            raise RuntimeError('getter failure')
        p.callbacks['feed'] = throws
        self.assertIs(c.hook(p), p.values['elementModel'])

    def test_bad_return_argument_count_self_and_cmd_abi_fail_open(self):
        for name in ('feed', 'elementModel', 'modelListener', 'getModel'):
            for abi in (('q', 2, '@', ':'), ('@', 3, '@', ':'), ('@', 2, '#', ':'), ('@', 2, '@', '@')):
                with self.subTest(name=name, abi=abi):
                    c, p, _ = self.fixture()
                    c.enabled = True
                    p.abis[name] = abi
                    self.assertIs(c.hook(p), p.values['elementModel'])
        c, p, _ = self.fixture()
        c.enabled = True
        p.info.abis['bottomBizType'] = OBJECT_ABI
        self.assertIs(c.hook(p), p.values['elementModel'])

    def test_returned_model_must_be_current_element_model(self):
        c, p, _ = self.fixture()
        c.enabled = True
        old = p.values['elementModel']
        p.values['elementModel'] = Native('KSSlideBottomCommonEntryModel')
        self.assertIs(c.filter(p, old), old)

    def test_same_info_reused_type_changes_during_identity_recheck(self):
        c, p, _ = self.fixture()
        c.enabled = True
        info = p.info
        meta = p.values['feed'].values['photoMeta']
        calls = [0]
        def mutate_on_second_info_read():
            calls[0] += 1
            if calls[0] == 2:
                info.values['bottomBizType'] = 38
        meta.callbacks['bottomEntryInfo'] = mutate_on_second_info_read
        self.assertIs(c.hook(p), p.values['elementModel'])
        self.assertIs(p.info, info)
        self.assertEqual(info.values['bottomBizType'], 38)

    def test_same_provider_reuse_reclassifies_current_source(self):
        c, p, _ = self.fixture()
        c.enabled = True
        self.assertIsNone(c.hook(p))
        other = Provider()
        p.values['feed'] = other.values['feed']
        p.info.values['bottomBizType'] = 14
        self.assertIs(c.hook(p), p.values['elementModel'])

    def test_current_owner_membership_class_and_reload_abi(self):
        for failure in ('owner', 'membership', 'class', 'reload', 'providers'):
            with self.subTest(failure=failure):
                c, p, g = self.fixture()
                c.enabled = True
                if failure == 'owner': p.values['modelListener'] = None
                if failure == 'membership': g.values['providers'] = []
                if failure == 'class': g.kind = 'UnknownGroup'
                if failure == 'reload': g.abis['reloadData'] = OBJECT_ABI
                if failure == 'providers': g.abis['providers'] = VOID_ABI
                self.assertIs(c.hook(p), p.values['elementModel'])
                c.refresh()
                self.assertEqual(g.reloads, 0)

    def test_refresh_current_owner_identity_dedup_across_pages(self):
        c, p, old = self.fixture()
        second = Provider()
        c.hook(second)
        new = Group(p, second, kind='KSSlideGroup')
        # No page/root/nav identity is represented in this permission model.
        c.enabled = True
        c.refresh()
        self.assertEqual((old.reloads, new.reloads), (0, 1))
        self.assertIsNone(new.last[p])
        self.assertIsNone(new.last[second])

    def test_off_rebuild_uses_current_native_not_saved_model(self):
        c, p, g = self.fixture()
        c.enabled = True
        c.refresh()
        self.assertIsNone(g.last[p])
        p.values['elementModel'] = Native('KSSlideBottomCommonEntryModel')
        c.enabled = False
        c.refresh()
        self.assertIs(g.last[p], p.values['elementModel'])
        self.assertEqual(g.reloads, 2)

    def test_filter_never_auto_reloads_or_retains_provider(self):
        import gc
        c, p, g = self.fixture()
        c.enabled = True
        for _ in range(10):
            c.hook(p)
        self.assertEqual(g.reloads, 0)
        ref = weakref.ref(p)
        g.values['providers'] = []
        del p
        gc.collect()
        self.assertIsNone(ref())
        self.assertEqual(len(c.providers), 0)

    def one_tail_toggle(self, coordinator):
        c, p, g = self.fixture(coordinator)
        c.enabled = True
        def tail(owner):
            g.after_reload = None
            owner.enabled = False
            owner.refresh()  # REAL nested refresh call from native reload tail
        g.after_reload = tail
        c.refresh()
        return c, p, g

    def test_legacy_drop_guard_reproduces_stale_tail_toggle(self):
        c, p, g = self.one_tail_toggle(LegacyDropCoordinator())
        self.assertFalse(c.enabled)
        self.assertIsNone(g.last[p])  # stale filtered result proves old guard failure
        self.assertEqual(g.reloads, 1)

    def test_pending_catchup_rebuilds_after_real_nested_tail_toggle(self):
        c, p, g = self.one_tail_toggle(Coordinator())
        self.assertFalse(c.enabled)
        self.assertIs(g.last[p], p.values['elementModel'])
        self.assertEqual(g.reloads, 2)
        self.assertFalse(c.refreshing)
        self.assertFalse(c.pending)

    def test_continuous_callback_is_bounded_pending_until_next_explicit(self):
        c, p, g = self.fixture()
        c.enabled = True
        def toggle_every_tail(owner):
            owner.enabled = not owner.enabled
            owner.refresh()
        g.after_reload = toggle_every_tail
        c.refresh()
        self.assertEqual(g.reloads, 2)
        self.assertTrue(c.pending)
        self.assertFalse(c.refreshing)
        # This extreme path can remain stale; it is NOT claimed fully solved.
        self.assertNotEqual(g.last[p] is None, c.enabled)
        g.after_reload = None
        c.refresh()
        self.assertEqual(g.reloads, 3)
        self.assertFalse(c.pending)
        self.assertEqual(g.last[p] is None, c.enabled)

if __name__ == '__main__':
    print('SOURCE CONTRACTS + INDEPENDENT PYTHON MODELS; no UIKit/Logos execution', flush=True)
    unittest.main(verbosity=2)
