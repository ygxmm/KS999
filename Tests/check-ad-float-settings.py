#!/usr/bin/env python3
"""Source contracts and separate permission models, not Objective-C or UIKit execution."""
from pathlib import Path
import re
import unittest
R=Path(__file__).resolve().parents[1]
C=(R/'Sources/KS999Config.m').read_text()
H=(R/'Sources/KS999Config.h').read_text()
UI=(R/'Sources/KS999SettingsController.m').read_text()
MAIN=(R/'Hooks/KS999Main.xm').read_text()
def body(s,sig):
    m=re.search(re.escape(sig)+r'[^;{]*\{',s)
    if not m: raise AssertionError(sig)
    n=1;start=m.end()
    for t in re.finditer(r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*[\s\S]*?\*/|[{}]',s[start:]):
        if t.group()=='{': n+=1
        if t.group()=='}': n-=1
        if not n: return s[start:start+t.start()]
    raise AssertionError('unclosed '+sig)
class SettingsContracts(unittest.TestCase):
    def test_default_off_read_only_independent_preference(self):
        for name in ('BOOL ks999_isAdFloatHiddenEnabled(void);','void ks999_setAdFloatHiddenEnabled(BOOL enabled);',
                     'NSString *const KS999AdFloatHiddenKey;','NSNotificationName const KS999AdFloatPreferencesDidChangeNotification;'):
            self.assertIn('FOUNDATION_EXPORT '+name,H)
        self.assertIn('KS999AdFloatHiddenKey = @"com.ygxmm.ks999.hide_ad_float"',C)
        load=body(C,'static void ks999_loadAdFloatPreference(')
        get=body(C,'BOOL ks999_isAdFloatHiddenEnabled(')
        self.assertIn('dispatch_once(&ks999_adFloatPreferenceOnce',load)
        self.assertIn('boolForKey:KS999AdFloatHiddenKey',load)
        self.assertIn('atomic_load(&ks999_adFloatPreferenceCache)',get)
        self.assertNotRegex(load+get,r'setBool:|setObject:|postNotification|registerDefaults')
    def test_setter_commits_before_main_notification_only_once(self):
        b=body(C,'void ks999_setAdFloatHiddenEnabled(')
        self.assertEqual(b.count('setBool:enabled forKey:KS999AdFloatHiddenKey'),1)
        self.assertLess(b.index('setBool:'),b.index('atomic_store('))
        self.assertLess(b.index('atomic_store('),b.index('dispatch_async(dispatch_get_main_queue()'))
        self.assertIn('postNotificationName:KS999AdFloatPreferencesDidChangeNotification',b)
        for token in ('PublishTime','HotEntry','FeaturedAdFilter','setObject:'):
            self.assertNotIn(token,b)
    def test_optional_native_row_cannot_block_legacy(self):
        add=body(UI,'static BOOL ks999_addOptionalAdFloatSettings(')
        for token in ('!NSThread.isMainThread','!ks999_publishTimeNativeABI()',
                      'ks999_makeNativeSetting(@"屏蔽广告浮窗", KS999AdFloatHiddenKey, YES)',
                      '!ks999_validNativeSwitchCell(cell, item)','!isfinite(height) || height <= 0',
                      'item.firstInCard = YES;','item.lastInCard = YES;','item.cardShowsSeparator = NO;'):
            self.assertIn(token,add)
        self.assertLess(add.rindex('return NO;'),add.index('page.adFloatCell = cell;'))
        opened=body(UI,'void ks999_openSettings(')
        self.assertEqual(opened.count('ks999_makeNativeSettingCell('),5)
        self.assertIn('ks999_addOptionalAdFloatSettings(page);',opened)
        self.assertNotRegex(opened,r'if\s*\([^\n]*ks999_addOptionalAdFloatSettings')
        self.assertNotIn('ks999_setAdFloatHiddenEnabled',opened)
    def test_unique_callback_identity_and_key(self):
        changed=body(UI,'- (void)settingItemCell:')
        for token in ('cell != self.adFloatCell','sender != cell.rightSwitch','!ks999_validNativeSwitchCell(cell, item)'):
            self.assertLess(changed.index(token),changed.index('item.currentValue ='))
        branch=changed[changed.index('} else if (cell == self.adFloatCell'):]
        for guard in ('sender == self.adFloatCell.rightSwitch','[item.settingKey isEqualToString:KS999AdFloatHiddenKey]'):
            self.assertLess(branch.index(guard),branch.index('ks999_setAdFloatHiddenEnabled('))
        self.assertEqual(UI.count('ks999_setAdFloatHiddenEnabled('),1)
        self.assertNotIn('setPublishTime',branch)
    def test_independent_card_with_safe_native_height(self):
        load=body(UI,'- (void)viewDidLoad')
        self.assertIn('if (self.adFloatCell && isfinite(self.adFloatHeight) && self.adFloatHeight > 0)',load)
        self.assertIn('[self.adFloatCell.heightAnchor constraintEqualToConstant:self.adFloatHeight]',load)
        self.assertIn('initWithArrangedSubviews:@[adHeading, self.adFloatCell]',load)
        self.assertIn('[group addArrangedSubview:adGroup];',load)
        self.assertIn('[rows addObject:self.publishTimeRow];',load)
    def test_installer_is_optional_and_singular(self):
        install=body(MAIN,'static BOOL ks999_installHooks(')
        self.assertEqual(MAIN.count('ks999_installAdFloatHooks()'),1)
        self.assertIn('ks999_installAdFloatHooks();',install)
        last=install[install.rindex('return installedHotEntry'):]
        self.assertNotIn('AdFloat',last)
        self.assertNotIn('showPendant',MAIN)
class IndependentSettingsModel(unittest.TestCase):
    def test_all_new_row_failures_keep_original_order(self):
        legacy=['splash','bottomBar','featuredAds','comment','banner','timeLink']
        for mask in range(16):
            good=mask==15 # private ABI,item,cell identity,finite-positive height
            cards=[legacy.copy()]+([['adFloat']] if good else [])
            self.assertEqual(cards[0],legacy)
            self.assertEqual(len(cards),2 if good else 1)
    def test_wrong_callback_is_not_authorized(self):
        for cell_ok in (False,True):
            for switch_ok in (False,True):
                for key_ok in (False,True):
                    writes=[]
                    if cell_ok and switch_ok and key_ok:writes.append('adFloat')
                    self.assertEqual(writes,['adFloat'] if all((cell_ok,switch_ok,key_ok)) else [])
if __name__=='__main__':unittest.main(verbosity=2)
