"""直播控件交接的生产接线合同，不代表真机像素验收。"""
from pathlib import Path
import sys,unittest
P=Path(sys.argv.pop(1)) if len(sys.argv)>1 and not sys.argv[1].startswith('-') else Path(__file__).resolve().parents[1]
def read(n):
 p=P/n
 return p.read_text() if p.is_file() else ''
L=read('Sources/KS999LivePreview.m');V=read('Sources/KS999Viewports.m');H=read('Hooks/KS999LivePreviewHooks.xm')
class Transitions(unittest.TestCase):
 def test_early_mount_reuses_single_writer(self):
  self.assertIn('- (void)viewWillAppear:(BOOL)animated {\n    %orig(animated);\n    ks999_updateLivePreviewControls(self);',H)
  self.assertEqual(H.count('- (void)layoutWithAnimation {'),1)
  self.assertIn('ks999_runLivePreviewLayout(self, ^{ %orig; });',H)
  self.assertNotIn('ks999_updateLivePreviewLayout(',L+H)
 def test_one_control_transaction(self):
  for x in ('[UIView performWithoutAnimation:^{','[CATransaction setDisableActions:YES];','@finally { [CATransaction commit]; }'):
   self.assertIn(x,L)
  self.assertIn('if (current != target) ks999_commitLiveControls(^{ constraint.constant = target; });',L)
  self.assertNotIn('setAnimationsEnabled:',L)
 def test_bound_neighbor_preparation_not_arbitrary_cells(self):
  body=V.partition('CGFloat ks999_livePreviewViewportExtensionForHost(')[2].partition('static BOOL ks999_videoZooming(')[0]
  for x in ('ks999_expandedFeedForHost(host)','ks999_liveCellCanPrepare(cell.index, table.currentIndex,','candidate.index == cell.index','matches != 1','[embed itemDelegate] != item','[item itemFeedInfo] != feed'):
   self.assertIn(x,body)
  self.assertNotIn('cell.index != table.currentIndex',body)
 def test_no_drag_end_late_correction(self):
  body=L.partition('void ks999_updateLivePreviewControls(')[2].partition('void ks999_refreshLivePreviewControls(')[0]
  self.assertNotIn('table.tracking',body)
  self.assertIn('ks999_livePreviewViewportExtensionForHost(embed.viewIfLoaded)',body)
 def test_reuse_is_identity_not_just_number(self):
  for x in ('state.embed != embed || state.feed != feed','state.feed = feed;','state.embed = embed;','preview.layout == layout && preview.parentViewController == embed && [embed liveFeed] == feed'):
   self.assertIn(x,L)
 def test_foreign_values_and_close_are_respected(self):
  self.assertIn('constraint.constant == state.appliedConstant',L)
  self.assertIn('ks999_commitLiveControls(^{ constraint.constant = state.nativeConstant; });',L)
  self.assertIn('if (!constraint) return;',L)
 def test_original_without_animation_only_after_ui_chain_validation(self):
  body=L.split('void ks999_runLivePreviewLayout(',1)[1]
  self.assertLess(body.index('ks999_updateLivePreviewControls(preview);'),body.index('if (ks999_livePreviewViewportExtensionForHost('))
  self.assertLess(body.index('!ks999_liveBottomAnchor(preview, &height, &guideTop)'),body.index('ks999_commitLiveControls(^{'))
  self.assertIn('{ nativeLayout(); return; }',body)
 def test_no_fake_goods_space_or_video_geometry(self):
  for x in ('dispatch_after','setContentOffset','renderViewController','additionalSafeAreaInsets','removeAllAnimations','layoutIfNeeded','reservedGoodsHeight','94.0'):
   self.assertNotIn(x,L+H)
if __name__=='__main__':unittest.main()
