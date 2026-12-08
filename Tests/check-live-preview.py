"""精选直播UI源码接线合同；不等同安装后的视觉回归。"""
from pathlib import Path
import sys,unittest
P=Path(sys.argv.pop(1)) if len(sys.argv)>1 and not sys.argv[1].startswith('-') else Path(__file__).resolve().parents[1]
def read(n):
 p=P/n
 return p.read_text() if p.is_file() else ''
V=read('Sources/KS999Viewports.m');L=read('Sources/KS999LivePreview.m');H=read('Hooks/KS999LivePreviewHooks.xm');M=read('Hooks/KS999Main.xm')
class LivePreviewContracts(unittest.TestCase):
 def test_scoped_only_live_preview_and_v2_layout(self):
  self.assertEqual(H.count('%hook '),2)
  for s in ('%hook KS999KwaiLivePreview\n','%hook KS999KwaiLivePreviewV2Layout\n','objc_lookUpClass("KSLivePreviewViewController")','objc_lookUpClass("KSLivePreviewV2ViewLayout")'):
   self.assertIn(s,H)
  self.assertNotIn('%hook UIView',H)
 def test_preview_only_in_current_featured_cell(self):
  body=V.partition('CGFloat ks999_livePreviewViewportExtensionForHost(')[2].partition('static BOOL ks999_videoZooming(')[0]
  for s in ('ks999_expandedFeedForHost(host)','"KSTEmbedLiveViewController"','"KSGRTabBarFeaturedBrowseViewController"','ks999_matchesPage(owner, 5, @"feature")','ks999_liveCellCanPrepare(cell.index, table.currentIndex,','matches != 1','"KSSLiveSlideViewItem"','[item feedLiveViewController] != embed','[embed itemDelegate] != item','[item itemFeedInfo] != feed','[embed isSmallScreenBrowsing]','![embed isModeTypePreview]','[embed isDetailLive]','ks999_visibleView(host, record.bar.window)'):
   self.assertIn(s,body)
 def test_exact_ui_chain_and_unique_anchor(self):
  for s in ('root.superview != host','root.nextResponder != preview','preview.removableContainerView != container','inner.superview != container','[layout realContentView] != inner','bottom.superview != inner','candidate.owningView != inner || anchor','if (bottomPin) return nil','if (guideHeight) return nil','NSLayoutAttributeHeight','NSLayoutAttributeNotAnAttribute','return bottomPin;'):
   self.assertIn(s,L)
 def test_no_renderer_frame_or_global_insets_mutation(self):
  for s in ('renderViewController','makeLayoutInsets','additionalSafeAreaInsets','setContentOffset','scrollTo','dispatch_after','layoutIfNeeded','setTransform:','setFrame:'):
   self.assertNotIn(s,H+L)
  self.assertNotRegex(L,r'\.(frame|bounds|transform)\s*=')
  self.assertEqual(L.count('constraint.constant = target;'),1)
 def test_deduplicated_native_value_and_foreign_writes(self):
  for s in ('state.constraint == bottomPin && currentPin == state.appliedConstant','ownsPin ? state.nativeConstant : currentPin','*guideTop = *height + nativePin - guideHeight.constant','state && current == state.appliedConstant ? state.nativeConstant : current','if (current != target) ks999_commitLiveControls(^{ constraint.constant = target; });','constraint.constant == state.appliedConstant)','ks999_commitLiveControls(^{ constraint.constant = state.nativeConstant; });'):
   self.assertIn(s,L)
 def test_exit_and_native_layout_hooks_once(self):
  self.assertIn('%orig;\n    ks999_updateLivePreviewControls(self);',H)
  self.assertIn('%orig(animated);\n    ks999_restoreLivePreviewControls(self);',H)
  self.assertIn('ks999_runLivePreviewLayout(self, ^{ %orig; });',H)
  self.assertIn('ks999_reconcileFeaturedMedia(bar);\n        ks999_refreshLivePreviewControls();',V)
  self.assertIn('ks999_liveCellCanPrepare(cell.index, table.currentIndex,',V)
  self.assertNotIn('table.tracking || table.dragging || table.decelerating',L)
 def test_runtime_abi_and_idempotent_registration(self):
  for s in ('if (installed) return YES;','@encode(void)','@encode(BOOL)','@encode(id)','method_getNumberOfArguments','method_getArgumentType'):
   self.assertIn(s,H)
  self.assertEqual(H.count('%init(KS999LivePreviewEntry,'),1)
  ctor=M.split('%ctor {',1)[1]
  self.assertLess(ctor.index('ks999_installLivePreviewHooks();'),ctor.index('dispatch_async('))
  self.assertIn('&& installedLivePreview && installedFollowDetail && installedQuicksilver;',M)
 def test_no_additional_settings_or_ad_filter_rewrite(self):
  self.assertNotIn('NSUserDefaults',H+L)
  self.assertNotIn('featuredFilter:',H+L)
  self.assertIn('ks999_isBottomBarTransparentEnabled()',V.partition('CGFloat ks999_livePreviewViewportExtensionForHost(')[2])
if __name__=='__main__':unittest.main()
