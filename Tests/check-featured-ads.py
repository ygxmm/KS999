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
    def test_three_exact_native_gates(self):
        self.assertEqual(H.count('%hook KS999KwaiFeaturedModelFilter'),1)
        for selector in ('featuredFilter','thanosFilter','followSlideFilter'):
            self.assertEqual(H.count('+ (BOOL)'+selector+':(id)feed'),1)
            self.assertIn('@selector('+selector+':)',H)
        self.assertIn('objc_lookUpClass("KSPageModelFilter")',H)
        self.assertNotIn('filterPrivateLive:',H)
    def test_original_gate_once_before_extra_veto(self):
        self.assertEqual(H.count('%orig(feed)'),3)
        for selector in ('featuredFilter','thanosFilter','followSlideFilter'):
            body=H.split('+ (BOOL)'+selector+':(id)feed {',1)[1].split('\n}',1)[0]
            self.assertEqual(body.count('%orig(feed)'),1)
            self.assertLess(body.index('%orig(feed)'),body.index('ks999_feedAllowedAfterNative(feed, nativeAllowed,'))
        self.assertIn('if (!nativeAllowed || !feed) return nativeAllowed;',H)
        self.assertIn('!ks999_featuredFeedAllowed(nativeAllowed, rules.filterAds, knownFeed, isAd)',H)
        self.assertIn('rules.filterAds = ks999_isFeaturedAdFilterEnabled();',H)
    def test_only_proven_marker_not_text_or_view_class(self):
        for token in ('objc_lookUpClass("KSFeed")','[feed isKindOfClass:rules.work]',
                      'const BOOL isAd = rules.filterAds && knownFeed &&',
                      '[feed respondsToSelector:@selector(kIsAd)] && [feed kIsAd]'):
            self.assertIn(token,H)
        for token in ('caption','titleLabel','feedType','KSAdTabBarFeedViewController','setHidden:','setContentOffset','scrollToIndex','setFeeds:','NSPredicate','valueForKey:'):
            self.assertNotIn(token,H)
    def test_global_playlet_promotion_shares_existing_ad_gate(self):
        self.assertIn('rules.playletInfo = rules.filterAds ? objc_lookUpClass("KSFeedAdPlayletRecreationInfo") : Nil;', H)
        self.assertEqual(H.count('ks999_isFeaturedAdFilterEnabled()'), 1)
        self.assertNotRegex(C+F+H, r'(?i)playlet_filter_mode|playletFilterMode|playletPair')
        self.assertEqual(C.count('@"过滤广告"'), 1)
        call = H.split('const BOOL isAd = ',1)[1].split(';',1)[0]
        self.assertRegex(call, r'^rules\.filterAds && knownFeed &&\s+\(\(\[feed respondsToSelector:@selector\(kIsAd\)\] && \[feed kIsAd\]\) \|\|\s+\(rules\.playletInfo && ks999_playletPromotion\(feed, rules\.playletInfo\)\)\)$')
        test = H.split('static BOOL ks999_playletPromotion(',1)[1].split('\n}',1)[0]
        for check in ('@"adPlayletRecreationInfo"', '![info isKindOfClass:infoClass]',
                      '@"relatedBizContext"', '@"playletExtParams"', 'ks999_plainVideo(feed)',
                      '@"isStandardSerialFeed"), NO)', '@"kste_isTubeFeed"), NO)',
                      '[(NSString *)context length]', '[(NSString *)params length]', '@catch'):
            self.assertIn(check, test)
        self.assertEqual(test.count('isKindOfClass:NSString.class'),2)
        for bad in ('kste_showTube', 'selectedVC', 'tunaPLCMeta', 'disclaimerMsgV2', 'nativeAllowed', 'featuredFilter:'):
            self.assertNotIn(bad, test)

    def test_runtime_abi_guards(self):
        for token in ('class_getClassMethod(filter,selectors[i])','class_getInstanceMethod(feed, @selector(kIsAd))','method_getNumberOfArguments(gate)!=3','method_getNumberOfArguments(marker) != 2','@encode(BOOL)','@encode(id)'):
            self.assertIn(token,H)
    def test_early_registration_and_retry(self):
        self.assertEqual(H.count('%init(KS999FeaturedAdEntry,'),1)
        self.assertIn('if (installed && listsInstalled && pageModelInstalled) return YES;',H)
        self.assertEqual(H.count('%init(KS999FeedAdListFilters,'),1)
        ctor=M.split('%ctor {',1)[1]
        install=M.split('static BOOL ks999_installHooks(void)',1)[1]
        self.assertLess(ctor.index('ks999_installFeaturedAdHooks();'),ctor.index('dispatch_async('))
        self.assertLess(install.index('ks999_installFeaturedAdHooks();'),install.index('ks999_nativeSettingsAvailable()'))
        self.assertIn('&& installedFeaturedAds && installedLivePreview && installedFollowDetail && installedQuicksilver;',install)
    def test_switch_persistent_default_off_no_registered_defaults(self):
        self.assertIn('KS999FeaturedAdFilterKey = @"com.ygxmm.ks999.filter_featured_ads";',F)
        self.assertIn('boolForKey:KS999FeaturedAdFilterKey',F)
        self.assertIn('setBool:enabled forKey:KS999FeaturedAdFilterKey',F)
        self.assertIn('atomic_store(&ks999_featuredAdFilterPreferenceCache, enabled)',F)
        self.assertIn('atomic_load(&ks999_featuredAdFilterPreferenceCache)',F)
        self.assertNotIn('registerDefaults',F)
    def test_real_third_row_has_identity_and_native_height(self):
        self.assertIn('@"过滤广告", KS999FeaturedAdFilterKey, YES',C)
        self.assertIn('heading, self.splashCell, self.bottomBarCell, self.featuredAdFilterCell',C)
        self.assertIn('ks999_validNativeSwitchCell(featuredAdFilterCell, featuredAdFilterItem)',C)
        self.assertIn('cell.baseSettingItem == item && [cell.rightSwitch isKindOfClass:UISwitch.class]',C)
        for token in ('cell == self.featuredAdFilterCell','sender == self.featuredAdFilterCell.rightSwitch','[item.settingKey isEqualToString:KS999FeaturedAdFilterKey]','[featuredAdFilterCell.class cellHeightWithItem:featuredAdFilterItem]','!isfinite(featuredAdFilterHeight)','featuredAdFilterCell.delegate = page;','ks999_setFeaturedAdFilterEnabled(sender.isOn);'):
            self.assertIn(token,C)
        self.assertNotIn('默认关闭',C)
    def test_list_outputs_preserve_type_order_and_unknowns(self):
        for alias,selector in (('KS999KwaiBrowseAdListFilter','filterOutput'),('KS999KwaiProfileAdModel','filterFeeds'),('KS999KwaiFollowAdModel','validFeedsWithObjects'),('KS999KwaiLocalAdModel','validFeedsWithObjects')):
            body=H.split('%hook '+alias,1)[1].split('%end',1)[0]
            self.assertEqual(body.count('%orig('),1)
            self.assertIn('ks999_filterFeedList(%orig(',body)
        for text in ('![output isKindOfClass:NSArray.class]', 'if (!removed) return output;',
                     '!ks999_feedAllowedAfterNative(feed, YES, rules)', '[removed addIndex:index]',
                     '[filtered removeObjectsAtIndexes:removed]', '[output isKindOfClass:NSMutableArray.class] ? filtered : [filtered copy]'):
            self.assertIn(text,H)
        self.assertNotIn('[feeds remove',H)
    def test_shared_page_model_output_and_native_gates(self):
        body=H.split('%hook KS999KwaiBasePageModel',1)[1].split('%end',1)[0]
        self.assertEqual(body.count('%orig('),1)
        self.assertIn('%orig(ks999_filterFeedList(output))',body)
        self.assertEqual(body.count('%orig('),1)
        self.assertIn('objc_lookUpClass("KSPageModel")',H)
        self.assertIn('class_getInstanceMethod(pageModel,@selector(updateModelOutput:))',H)
        self.assertIn('ks999_adMethodType(update,UINT_MAX,@encode(void))',H)
        self.assertIn('ks999_adMethodType(update,2,@encode(id))',H)
        self.assertIn('pageModelInstalled',H)
        # 搜索Banner/开屏/live-specific advert不是KSFeed列表标记出口，不能谎称本门覆盖。
        self.assertNotIn('KSAdSearchResultSingleColumnFeedBannerViewModel',H)
        self.assertNotIn('KSAdNeoLivePageModel',H)
    def test_policy_does_not_restore_native_denied_feed(self):
        self.assertIn('nativeAllowed && !(enabled && knownFeed && isAd)',read('Headers/KS999FeaturedAdPolicy.h'))
    def test_new_module_in_wildcard_build(self):
        self.assertIn('$(wildcard Hooks/*.xm Sources/*.m)',read('Makefile'))
        self.assertIn('ks999_installFeaturedAdHooks',read('Headers/KS999FeaturedAdNative.h'))
if __name__=='__main__':unittest.main()
