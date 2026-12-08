"""独立启动路径接线合同；不替代 UIKit 或最终候选视觉验收。"""
from pathlib import Path
import re
import sys
import unittest
P=Path(sys.argv.pop(1)) if len(sys.argv)>1 and not sys.argv[1].startswith('-') else Path(__file__).resolve().parents[1]
def read(name):
    p=P/name
    return p.read_text() if p.exists() else ''
Q=read('Sources/KS999Quicksilver.m')
H=read('Hooks/KS999QuicksilverHooks.xm')
D=read('Sources/KS999DetailCanvas.m')
B=read('Sources/KS999BottomBar.m')
M=read('Hooks/KS999Main.xm')
class Contract(unittest.TestCase):
    def test_two_exact_native_entries_only(self):
        methods=re.findall(r'^- \([^)]*\)([^\n{]+)',H,re.M)
        self.assertEqual(len(methods),2)
        self.assertTrue(any('createPhotoLayoutInfoBy:' in x for x in methods))
        self.assertTrue(any('setupBottomBar' in x for x in methods))
        self.assertEqual(H.count('%orig(feed)'),1)
        self.assertEqual(H.count('%orig;'),1)
        for bad in ('quickPhonePlayerFrameFor','waynePlayerDidRenderFirstVideoFrame','viewDidLayoutSubviews','exitNormally','destory'):
            self.assertNotIn('@selector('+bad,H)
    def test_scope_is_independent_and_finally_restored(self):
        self.assertIn('static KS999QuicksilverScope *ks999_quicksilverScope;',Q)
        self.assertIn('previous=ks999_quicksilverScope',Q)
        self.assertIn('@finally { ks999_quicksilverScope=previous; }',Q)
        self.assertNotIn('ks999_detailScope=',Q)
        self.assertIn('ks999_quicksilverPhotoScopeActive()',D)
        self.assertIn('ks999_planQuicksilverPhotoInput(config,model,result,&target)',D)
    def test_only_temporary_slide_input_is_changed(self):
        body=D.partition('id ks999_buildFollowPhotoConfig(')[2].partition('// 单一底部表现状态')[0]
        self.assertEqual(body.count('nativeBuilder()'),1)
        self.assertIn('input.slideVCSize=target;',body)
        quick=body.partition('if (ks999_quicksilverPhotoScopeActive())')[2].partition('return result;')[0]
        for bad in ('feedBottomBarHeight=','isTransparentBottomBar=','playerSize=', 'browseVCSize='):
            self.assertNotIn(bad,quick)
        self.assertNotRegex(Q,r'\b(?:input|config)\.(?:slideVCSize|browseVCSize|feedBottomBarHeight|isTransparentBottomBar|playerSize)\s*=')
    def test_owner_argument_and_model_exactly_match(self):
        for value in ('window.rootViewController','owner.barView!=bar','bar.rootVC','player.superview==view',
                      'owner.feed==scope.feed','owner.browseLayoutConfig==scope.config','? [model feed] : nil;',
                      'object_getClass(owner)==objc_lookUpClass("KSQuicksilverViewController")'):
            self.assertIn(value,Q)
        self.assertIn('ks999_quicksilverCanNormalize(facts)',Q)
        self.assertIn('ks999_quicksilverTakeInput(&scope->consumed,facts)',Q)
    def test_only_active_duo_modes_block_startup_canvas(self):
        # PID 24175：三个 Duo 模式均为假，Pad 视频策略为真。
        guard = re.search(r'\bf\.nonDuo\s*=\s*([^;]+);', Q)
        self.assertIsNotNone(guard)
        self.assertEqual(set(re.split(r'\s*&&\s*', guard.group(1).strip())), {
            'exact', '![owner shouldUseDuoLayoutRules]', '![owner useDuoSingleImageLayout]',
            '![owner shouldUseDuoPlayerLayout]',
        })
        self.assertNotIn('duoUsesPadVideoPolicy', H + read('Headers/KS999QuicksilverNative.h'))
    def test_existing_detail_scope_remains_narrow(self):
        self.assertIn('page.navigationController.topViewController!=page',D)
        body=D.partition('id ks999_buildFollowPhotoConfig(')[2].partition('// 单一底部表现状态')[0]
        self.assertIn('if (ks999_quicksilverPhotoScopeActive())',body)
        self.assertLess(body.index('if (ks999_quicksilverPhotoScopeActive())'),body.index('!sameArguments'))
        self.assertIn('input.feedBottomBarHeight=0;',body)
        self.assertIn('ks999_detailPageReady(b.page)',body)
    def test_background_uses_existing_writer_and_detach_restore(self):
        self.assertIn('ks999_updateCubeBottomBar(bar,nil);',Q)
        self.assertIn('ks999_quicksilverOwnsBottomBar(bar)',B)
        self.assertIn('if (bar.rootVC) ks999_requestViewportUpdate(bar);',B)
        self.assertIn('layer.superlayer == bar.layer',B)
        self.assertNotIn('layer.hidden =',Q)
        # 归属只认结构；不能在returned先置位时提前还出一帧旧背景。
        ownership=Q.partition('BOOL ks999_quicksilverOwnsBottomBar(')[2].partition('static KS999QuicksilverFacts ks999_quicksilverFacts(')[0]
        self.assertNotIn('hasReturnToFeaturedNormally',ownership)
    def test_install_is_early_and_late_idempotent(self):
        self.assertIn('static BOOL installed;',H)
        self.assertIn('if (installed) return YES;',H)
        self.assertIn('class_getInstanceMethod(cls,@selector(createPhotoLayoutInfoBy:))',H)
        self.assertEqual(M.count('ks999_installQuicksilverHooks()'),2)
        self.assertIn('class_getInstanceMethod(input,@selector(setSlideVCSize:)),3,@encode(void)',H)
        self.assertIn('strcmp(sizeArgument,@encode(CGSize))!=0',H)
    def test_no_second_geometry_writer_or_timer(self):
        for bad in ('setFrame:', '.frame=', '.bounds=', 'dispatch_after','dispatch_async','layoutIfNeeded',
                    'resetComponentFrame','callPlayerPlay','setPlayerView:', 'setBrowseLayoutConfig:'):
            self.assertNotIn(bad,Q+H)
        original=read('Sources/KS999Viewports.m')
        self.assertEqual(original.count('[photo resetComponentFrame];'),1)
if __name__=='__main__': unittest.main(verbosity=2)
