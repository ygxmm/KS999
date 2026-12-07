"""精选广告的源码接线合同；不代替新版真机过滤与分页验收。"""
from pathlib import Path
import re,sys,unittest
P=Path(sys.argv.pop(1)) if len(sys.argv)>1 and not sys.argv[1].startswith('-') else Path(__file__).resolve().parents[1]
def read(p):
    q=P/p
    return q.read_text() if q.is_file() else ''
H=read('Hooks/KS999FeaturedAdHooks.xm')
M=read('Hooks/KS999Main.xm')
C=read('Sources/KS999SettingsController.m')
F=read('Sources/KS999Config.m')
class FeaturedAdContracts(unittest.TestCase):
    def test_one_exact_native_gate(self):
        self.assertIn('%hook KS999KwaiFeaturedModelFilter',H)
        self.assertEqual(H.count('+ (BOOL)featuredFilter:(id)feed'),1)
        self.assertIn('objc_lookUpClass("KSPageModelFilter")',H)
        self.assertNotRegex(H,r'\+ \(BOOL\)(?:thanosFilter|followSlideFilter)')
    def test_original_gate_once_before_extra_veto(self):
        self.assertEqual(H.count('%orig(feed)'),1)
        self.assertLess(H.index('%orig(feed)'),H.index('ks999_isFeaturedAdFilterEnabled()'))
        self.assertIn('if (!nativeAllowed || !enabled) return nativeAllowed;',H)
        self.assertIn('ks999_featuredFeedAllowed(nativeAllowed, enabled, knownFeed, isAd)',H)
    def test_only_proven_marker_not_text_or_view_class(self):
        for token in ('objc_lookUpClass("KSFeed")','[feed isKindOfClass:feedClass]','[feed respondsToSelector:@selector(kIsAd)]','knownFeed ? [feed kIsAd] : NO'):
            self.assertIn(token,H)
        for token in ('caption','titleLabel','feedType','KSAdTabBarFeedViewController','setHidden:','setContentOffset','scrollToIndex','setFeeds:','NSPredicate','valueForKey:'):
            self.assertNotIn(token,H)
    def test_runtime_abi_guards(self):
        for token in ('class_getClassMethod(filter, @selector(featuredFilter:))','class_getInstanceMethod(feed, @selector(kIsAd))','method_getNumberOfArguments(gate) != 3','method_getNumberOfArguments(marker) != 2','@encode(BOOL)','@encode(id)'):
            self.assertIn(token,H)
    def test_early_registration_and_retry(self):
        self.assertEqual(H.count('%init(KS999FeaturedAdEntry,'),1)
        self.assertIn('if (installed) return YES;',H)
        ctor=M.split('%ctor {',1)[1]
        install=M.split('static BOOL ks999_installHooks(void)',1)[1]
        self.assertLess(ctor.index('ks999_installFeaturedAdHooks();'),ctor.index('dispatch_async('))
        self.assertLess(install.index('ks999_installFeaturedAdHooks();'),install.index('ks999_nativeSettingsAvailable()'))
        self.assertIn('&& installedFeaturedAds && installedLivePreview;',install)
    def test_switch_persistent_default_off_no_registered_defaults(self):
        self.assertIn('KS999FeaturedAdFilterKey = @"com.ygxmm.ks999.filter_featured_ads";',F)
        self.assertIn('boolForKey:KS999FeaturedAdFilterKey',F)
        self.assertIn('setBool:enabled forKey:KS999FeaturedAdFilterKey',F)
        self.assertIn('atomic_store(&ks999_featuredAdFilterPreferenceCache, enabled)',F)
        self.assertIn('atomic_load(&ks999_featuredAdFilterPreferenceCache)',F)
        self.assertNotIn('registerDefaults',F)
    def test_real_third_row_has_identity_and_native_height(self):
        self.assertIn('@"精选过滤广告", KS999FeaturedAdFilterKey, YES',C)
        self.assertIn('heading, self.splashCell, self.bottomBarCell, self.featuredAdFilterCell',C)
        for token in ('featuredAdFilterCell.baseSettingItem != featuredAdFilterItem','cell == self.featuredAdFilterCell','sender == self.featuredAdFilterCell.rightSwitch','[item.settingKey isEqualToString:KS999FeaturedAdFilterKey]','[cellClass cellHeightWithItem:featuredAdFilterItem]','!isfinite(featuredAdFilterHeight)','featuredAdFilterCell.delegate = page;','ks999_setFeaturedAdFilterEnabled(sender.isOn);'):
            self.assertIn(token,C)
        self.assertNotIn('默认关闭',C)
    def test_policy_does_not_restore_native_denied_feed(self):
        self.assertIn('nativeAllowed && !(enabled && knownFeed && isAd)',read('Headers/KS999FeaturedAdPolicy.h'))
    def test_new_module_in_wildcard_build(self):
        self.assertIn('$(wildcard Hooks/*.xm Sources/*.m)',read('Makefile'))
        self.assertIn('ks999_installFeaturedAdHooks',read('Headers/KS999FeaturedAdNative.h'))
if __name__=='__main__':unittest.main()
