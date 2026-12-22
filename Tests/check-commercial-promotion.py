#!/usr/bin/env python3
"""商业推广：检查原生接线，抽取生产回调在宿主验证。无 UIKit、实际运行时及广告样本。"""
import re, subprocess, tempfile, unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
def read(file): return (ROOT / file).read_text(encoding='utf8')
SRC = read('Sources/KS999CommercialPromotion.m')
UI = read('Sources/KS999SettingsController.m')
CONFIG = read('Sources/KS999Config.m')
EXPECTED = '''KSFeaturedPLCProvider KSFeaturedPLCCardProvider KSNovelDramaGuideBottomProvider
KSNovelDramaGuideV2Provider KSSlideNovelVideoActionBarProvider KSLongToShortUnlockExternalProvider
KSLongToShortGuideV2Provider KSNovelDramaUnlockTruckProvider KSNovelDramaAdPaymentProvider
KSMerchantCardProvider KSMerchantDynamikProvider KSSlideAdFansTopActionBarProvider
KSSlideAdTKBarProvider KSSlideAdTopActionbarProvider KSSlideAdTkCommonActionBarProvider
KSSlideInstreamAdBottomBarProvider KSSlideAdSerialMetaBottomProvider KSSlideMidRollAdV2ActionBarProvider'''.split()

class Promotions(unittest.TestCase):
    def test_scope(self):
        self.assertCountEqual(re.findall(r'^    X\((\w+)\)', SRC, re.M), EXPECTED)
        self.assertCountEqual(re.findall(r'^    X\((\w+), (\w+)\)', SRC, re.M), [
            ('KSThanosFeedAdBottomProvider', 'shouldShowView'), ('KSAdTKBottomActionBarComponent', 'enableShowTK')])
        for token in ('subviews', 'removeFromSuperview', 'UILabel', '小'+'说剧', 'setIsShow:', 'setHidden:',
                      'openGuideURL:', 'setFeed:', 'setIsRealShow:', 'viewDidLayoutSubviews', 'KSSlideBottomCommonEntryProvider'):
            self.assertNotIn(token, SRC)
        self.assertEqual(SRC.count('MSHookMessageEx('), 1)
        self.assertEqual(read('Hooks/KS999Main.xm').count('ks999_installCommercialPromotionHooks();'), 1)
        for check in ('if (*target) return;', 'if (!cls) return;', 'ks999_hotEntryMethodMatches(method, type)',
                      'method == class_getInstanceMethod(class_getSuperclass(cls), cmd)'):
            self.assertLess(SRC.index(check), SRC.index('MSHookMessageEx('))

    def test_ui(self):
        self.assertEqual(UI.count('@"屏蔽视频推广条"'), 1)
        self.assertEqual(UI.count('ks999_setCommercialPromotionHiddenEnabled('), 1)
        callback = UI.split('else if (cell == self.commercialPromotionCell', 1)[1].split('} else', 1)[0]
        for check in ('sender == self.commercialPromotionCell.rightSwitch', 'item == self.commercialPromotionItem',
                      'isEqualToString:KS999CommercialPromotionHiddenKey'):
            self.assertLess(callback.index(check), callback.index('ks999_setCommercialPromotionHiddenEnabled'))
        self.assertLess(callback.index('ks999_setCommercialPromotionHiddenEnabled'), callback.index('ks999_refreshCommercialPromotions();'))
        load = CONFIG.split('static void ks999_loadCommercialPromotionHiddenPreference(', 1)[1].split('void ks999_setCommercialPromotionHiddenEnabled(', 1)[0]
        self.assertIn('boolForKey:KS999CommercialPromotionHiddenKey', load)
        self.assertNotIn('setBool:', load)
        setter = CONFIG.split('void ks999_setCommercialPromotionHiddenEnabled(',1)[1].split('}',1)[0]
        self.assertLess(setter.index('setBool:enabled forKey:KS999CommercialPromotionHiddenKey'), setter.index('atomic_store('))

    def test_groups_and_non_group_plc(self):
        common = read('Sources/KS999HotEntry.m')
        for token in ('indexOfObjectIdenticalTo:provider', 'ks999_slideCurrentGroup(provider)', 'if (!matches(provider)) continue;',
                      'ks999_reloadSlideProviderGroups(ks999_hotEntryProviders, ks999_hotEntryIsProvider)'):
            self.assertIn(token, common)
        self.assertIn('NSPointerFunctionsWeakMemory', SRC)
        self.assertIn('ks999_reloadSlideProviderGroups(ks999_promotionProviders, ks999_isPromotionProvider)', SRC)
        plc = SRC.split('static BOOL ks999_videoPLCBanned(',1)[1].split('static BOOL ks999_isPromotionProvider',1)[0]
        for token in ['KSTunaPLCSingleController','KSTunaPLCController','KSHomeFeedCell','KSCoronaDetailContentPLC',
                      'KSFeedVideoWidgetComponent','@selector(delegate)','return banned;', 'ks999_nativePLCBanned(controller, cmd)']:
            self.assertIn(token, plc)
        self.assertNotIn('KSFeaturedPLCProvider', plc)
        self.assertIn('"KSTunaPLCBaseController", "isBannedPLCView"', SRC)

    def test_host_callbacks(self):
        # 直接编译生产宏。仅换掉主线程查询及 Foundation 弱表登记，不重写返回逻辑。
        table = SRC[SRC.index('#define KS999_PROMOTION_MODELS'):SRC.index('static NSHashTable')]
        callbacks = SRC[SRC.index('static id ks999_promotionModel('):SRC.index('@protocol KS999PromotionPLC')]
        callbacks = callbacks.replace('NSThread.isMainThread','on_main').replace('[ks999_promotionProviders addObject:provider]', '++tracked')
        harness = r'''
#include <assert.h>
#include <stdint.h>
#include <stdbool.h>
#include <stdio.h>
typedef void *id, *SEL, *Class;
typedef bool BOOL;
#define nil NULL
static int calls,tracked,rows,samples;
static bool on_main,enabled,permit;
static id value;
static Class object_getClass(id p) { return p; }
static bool ks999_isCommercialPromotionHiddenEnabled(void) { return enabled; }
static id model(id p,SEL op) { (void)p; (void)op; ++calls; return value; }
static BOOL gate(id p,SEL op) { (void)p; (void)op; ++calls; return permit; }
'''
        checks = r'''
#define TRY_MODEL(T) do { \
    ks999_target_##T = &tracked; ks999_orig_##T = model; ++rows; \
    for (int i=0;i<16;i++) { \
        enabled=i&1; on_main=i&2; value=(i&4)?&value:nil; \
        bool same=i&8; id p=same?(id)&tracked:(id)&calls; calls=tracked=0; \
        id got=ks999_hook_##T(p,nil); \
        assert(calls==1 && tracked==(same&&on_main&&value)); \
        assert(got==((enabled&&on_main&&same)?nil:value)); ++samples; \
    } \
} while(0);
#define TRY_GATE(T,S) do { \
    ks999_target_##T=&tracked; ks999_orig_##T=gate; ++rows; \
    for (int i=0;i<8;i++) { \
        enabled=i&1; permit=i&2; bool same=i&4; calls=0; \
        bool got=ks999_hook_##T(same?(id)&tracked:(id)&calls,nil); \
        assert(calls==1 && got==(permit&&(!same||!enabled))); ++samples; \
    } \
} while(0);
int main(void){
    KS999_PROMOTION_MODELS(TRY_MODEL)
    KS999_PROMOTION_GATES(TRY_GATE)
    printf("%d %d",rows,samples); return 0;
}
'''
        with tempfile.TemporaryDirectory() as d:
            out = Path(d)/'promo'
            subprocess.run(['cc','-std=c11','-Wall','-Werror','-x','c','-o',str(out),'-'],
                           input=harness+table+callbacks+checks, text=True,check=True)
            self.assertEqual(subprocess.check_output([str(out)], text=True), '20 304')

if __name__ == '__main__': unittest.main()
