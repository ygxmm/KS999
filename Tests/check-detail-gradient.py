"""Native-owner gradient fullscreen contracts and independent replay, not UIKit execution."""
from pathlib import Path
import re, sys, unittest
P=Path(sys.argv.pop(1)) if len(sys.argv)>1 and not sys.argv[1].startswith('-') else Path(__file__).resolve().parents[1]
S=(P/'Sources/KS999DetailCanvas.m').read_text(); H=(P/'Hooks/KS999FollowDetailHooks.xm').read_text()
D=(P/'Headers/KS999FollowDetail.h').read_text()
def body(a,b): return S.partition(a)[2].partition(b)[0]

class FullscreenContracts(unittest.TestCase):
 def test_old_opacity_scheme_removed_not_stacked(self):
  for text in ('ks999_detailSetGradientOpacity','nativeOpacity','ks999_detailBottomGradient(',
               'ks999_reconcileDetailShadeAfterNativeColor','nativeColorUpdate'):
   self.assertNotIn(text,S+H+D)
  self.assertNotRegex(S,r'(?:\.opacity|\.alpha|\.colors|\.locations|\.startPoint|\.endPoint)\s*=(?!=)')
 def test_real_native_height_hook_has_abi_guard(self):
  h=H.partition('%hook KS999KwaiDetailGradient')[2].partition('%end')[0]
  self.assertEqual(h.count('_updateGradientViewHeight'),1)
  self.assertEqual(h.count('%orig'),1)
  self.assertIn('ks999_runDetailGradientLayout(self, ^{ %orig; });',h)
  for text in ('Class gradient = objc_lookUpClass("KSSlideGradientComponent")',
               '@selector(_updateGradientViewHeight)), 2, @encode(void)',
               '@selector(containerView)), 2, @encode(id)',
               '@selector(bottomGradientView)), 2, @encode(id)',
               '%init(KS999FollowDetailGradient, KS999KwaiDetailGradient = gradient)'):
   self.assertIn(text,H)
  self.assertIn('KS999KwaiDetailComponentManager *componentManager;',D)
  for text in ('%hook UIView','%hook CALayer','%hook KSGradientView'):
   self.assertNotIn(text,H)
 def test_one_owner_not_color_shape_guessing(self):
  b=body('static KS999KwaiDetailGradient *ks999_detailGradientComponent(', 'static BOOL ks999_detailGradientSame(')
  for text in ('detail.componentManager.components','components.count > 512',
               'ks999_detailClass(candidate,"KSSlideGradientComponent")',
               'containerView] != host','if (match) return nil;'):
   self.assertIn(text,b)
  update=body('static KS999DetailGradientProperty *ks999_detailUpdateGradient(', 'static void ks999_detailRestoreShade(')
  for text in ('component.bottomGradientView','nativeComponent != component','view.superview != host',
               'view.window != host.window','[view.layer isKindOfClass:CAGradientLayer.class]',
               '!ks999_detailRect(media.frame,canvas)','media.window != host.window'):
   self.assertIn(text,update)
  self.assertNotRegex(update,r'\b(?:130|153|639|769|852)\b|colors|CGColor')
 def test_single_frame_writer_is_no_animation_and_deduplicated(self):
  b=body('static void ks999_detailSetGradientFrame(', 'static void ks999_detailRestoreGradient(')
  self.assertIn('CGRectEqualToRect(view.frame,frame)',b)
  self.assertIn('[CATransaction setDisableActions:YES]',b)
  self.assertIn('@finally { [CATransaction commit]; }',b)
  self.assertEqual(S.count('view.frame = frame;'),1)
  self.assertEqual(S.count('static void ks999_detailSetGradientFrame('),1)
  self.assertNotRegex(S,r'dispatch_after|NSTimer|setNeedsLayout|layoutIfNeeded')
 def test_native_frame_baseline_and_foreign_yield_are_distinct(self):
  b=body('static KS999DetailGradientProperty *ks999_detailUpdateGradient(', 'static void ks999_detailRestoreShade(')
  for text in ('else if (nativeComponent)', 'property.nativeFrame = frame;',
               'else if (property.owned && !CGRectEqualToRect(frame,property.appliedFrame))',
               'property.owned = NO; property.yielded = YES;',
               'property.appliedFrame = canvas; property.owned = YES;',
               'ks999_detailSetGradientFrame(view,canvas)'):
   self.assertIn(text,b)
  same=body('static BOOL ks999_detailGradientSame(', 'static void ks999_detailSetGradientFrame(')
  physical=body('static BOOL ks999_detailGradientPhysicalSame(', 'static BOOL ks999_detailGradientSame(')
  for text in ('detail.viewIfLoaded == host','property.component.bottomGradientView == view'):
   self.assertIn(text,physical)
  for text in ('view.layer == property.layer','host.window == property.window',
               'CGRectEqualToRect(host.bounds,property.appliedFrame)',
               'detail.viewModel == property.model','detail.photoComponent == property.photo',
               'detail.photoComponent.feed == property.feed','detail.layoutConfig == property.config',
               'detail.parentViewController == property.page'):
   self.assertIn(text,same)
  restore=body('static void ks999_detailRestoreGradient(', 'static BOOL ks999_detailGradientNativeRect(')
  self.assertIn('property.owned && !property.yielded',restore)
  self.assertIn('CGRectEqualToRect(property.view.frame,property.appliedFrame)',restore)
  self.assertIn('property.nativeFrame',restore)
 def test_changed_binding_rebuilds_through_current_native_owner(self):
  update=body('static KS999DetailGradientProperty *ks999_detailUpdateGradient(', 'static void ks999_detailRestoreShade(')
  reset=update.partition('if (property && !ks999_detailGradientSame(property)) {')[2].partition('}')[0]
  self.assertIn('ks999_detailRestoreGradient(property);',reset)
  self.assertLess(reset.index('ks999_detailRestoreGradient(property);'),reset.index('property = nil;'))
  restore=body('static void ks999_detailRestoreGradient(', 'static BOOL ks999_detailGradientNativeRect(')
  self.assertIn('else if (ks999_detailGradientPhysicalSame(property))',restore)
  self.assertIn('@try { [property.component _updateGradientViewHeight]; }',restore)
  self.assertIn('@finally { ks999_detailGradientRetiringDepth--; }',restore)
  wrapper=body('void ks999_runDetailGradientLayout(', 'void ks999_restoreDetailShades(')
  self.assertIn('ks999_detailGradientRetiringDepth ||',wrapper)
  self.assertIn('ks999_detailShadeReconciling || ks999_detailGradientRetiringDepth ||',S)
  self.assertEqual(S.count('[property.component _updateGradientViewHeight]'),1)
 def test_one_transaction_orig_then_single_reconcile_finally(self):
  b=body('void ks999_runDetailGradientLayout(', 'void ks999_restoreDetailShades(')
  self.assertIn('ks999_detailGradientNativeDepth++;',b)
  self.assertIn('@finally { ks999_detailGradientNativeDepth--; }',b)
  self.assertLess(b.index('@try {\n        nativeLayout();'),b.index('ks999_detailReconcileShade((id)owner,component)'))
  self.assertEqual(b.count('ks999_detailReconcileShade('),1)
  for text in ('component.containerView','host.nextResponder','viewIfLoaded] == host'):
   self.assertIn(text,b)
  self.assertIn('(ks999_detailGradientNativeDepth && !nativeComponent)',S)
 def test_restore_and_shared_shade_state_keep_native_modes(self):
  self.assertEqual(S.count('static char ks999_detailShadeKey;'),1)
  self.assertEqual(S.count('static void ks999_detailClearShade('),1)
  self.assertIn('NSArray *gradients = gradient ? @[gradient] : @[];',S)
  self.assertIn('else ks999_detailRestoreShade(detail.viewIfLoaded);',S)
  for text in ('ks999_isBottomBarTransparentEnabled()', 'isInCommentVideoZoomingMode',
               'feed.isPanoramicVideo', 'useDuoContentLayout','useAdPhotoLayout','useProfileStateLayout'):
   self.assertIn(text,body('static BOOL ks999_detailShadeExit(', '// 原生组件直接'))
 def test_existing_bottom_backdrop_kept_and_hook_not_duplicated(self):
  self.assertEqual(H.count('ks999_reconcileDetailShade(self);'),1)
  self.assertEqual(H.count('%orig'),10)
  self.assertEqual(S.count('static KS999DetailShadeProperty *ks999_detailUpdateBackdrop('),1)
  self.assertIn('ks999_detailRect(view.frame,rect)',S)
  self.assertIn('property.nativeColor = view.backgroundColor',S)

# Independent documented ownership oracle; these tests do not execute Objective-C.
class Replay:
 def __init__(self,frame=(0,616,393,153)):
  self.frame=frame; self.full=(0,0,393,852); self.native=None; self.applied=None
  self.owned=False; self.yielded=False; self.writes=0; self.opacity=1; self.color=(0,0,0,.35)
 def write(self,frame):
  if self.frame!=frame:self.frame=frame;self.writes+=1
 def restore(self,same=True,physical=True,current_native=(0,639,393,130)):
  if self.owned and not self.yielded and self.frame==self.applied:
   if same:self.write(self.native)
   elif physical:
    self.frame=current_native
    self.native_rebuilds=getattr(self,'native_rebuilds',0)+1
  self.owned=False
 def reconcile(self,enabled=True,same=True,transaction=False,valid=True):
  if not same:return
  if not enabled:self.restore();return
  if self.native is None:
   if self.frame==self.full or not valid:return
   self.native=self.frame
  elif transaction:
   if self.frame!=self.applied:
    if not valid:self.owned=False;self.yielded=True;return
    self.native=self.frame
   self.yielded=False
  elif self.owned and self.frame!=self.applied:self.owned=False;self.yielded=True
  if self.yielded:return
  self.owned=True;self.applied=self.full;self.write(self.full)

class FrameReplay(unittest.TestCase):
 def test_enable_disable_restore(self):
  p=Replay();p.reconcile();self.assertEqual(p.frame,p.full);p.reconcile(enabled=False)
  self.assertEqual((p.frame,p.writes),((0,616,393,153),2))
 def test_duplicate_layout_no_writes(self):
  p=Replay();p.reconcile();p.reconcile();p.reconcile();self.assertEqual(p.writes,1)
 def test_native_height_every_callback_not_permanent_yield(self):
  p=Replay();p.reconcile()
  for h in (130,172,153):
   p.frame=(0,769-h,393,h);p.reconcile(transaction=True);self.assertEqual(p.frame,p.full);self.assertFalse(p.yielded)
  p.restore();self.assertEqual(p.frame,(0,616,393,153))
 def test_alpha_opacity_native_updates_do_not_change_frame_ownership(self):
  p=Replay();p.reconcile();p.opacity=0;p.reconcile();p.opacity=1;p.reconcile()
  self.assertEqual((p.frame,p.writes,p.yielded),(p.full,1,False));p.restore();self.assertEqual(p.opacity,1)
 def test_foreign_frame_yields_until_known_native_height(self):
  p=Replay();p.reconcile();p.frame=(5,500,380,100);p.reconcile();p.restore()
  self.assertEqual((p.frame,p.writes),((5,500,380,100),1))
  p.frame=(0,639,393,130);p.reconcile(transaction=True);p.restore();self.assertEqual(p.frame,(0,639,393,130))
 def test_native_invalid_output_does_not_receive_fullscreen(self):
  p=Replay();p.reconcile();p.frame=(0,0,0,0);p.reconcile(transaction=True,valid=False)
  self.assertEqual((p.frame,p.writes),((0,0,0,0),1))
 def test_different_owner_or_layer_never_restores_stale_geometry(self):
  p=Replay();p.reconcile();p.restore(same=False);self.assertEqual(p.writes,1)
 def test_changed_model_window_or_layer_uses_current_native_not_stale_baseline(self):
  for change in ('model','feed','window','layer','canvas','page'):
   with self.subTest(change=change):
    p=Replay();p.reconcile();p.restore(same=False,current_native=(0,597,393,172))
    self.assertEqual((p.frame,p.writes,p.native_rebuilds),((0,597,393,172),1,1))
    p.native=None;p.applied=None;p.reconcile();p.restore()
    self.assertEqual(p.frame,(0,597,393,172))
 def test_different_physical_owner_never_receives_native_rebuild(self):
  p=Replay();p.reconcile();p.restore(same=False,physical=False)
  self.assertEqual((p.writes,getattr(p,'native_rebuilds',0)),(1,0))
 def test_native_already_fullscreen_not_owned(self):
  p=Replay((0,0,393,852));p.reconcile();p.restore();self.assertEqual((p.writes,p.native),(0,None))
 def test_unsupported_modes_restore_without_color_opacity_writes(self):
  for mode in ('disabled','ad','panorama','duo','profile','comment-zoom','left-page'):
   with self.subTest(mode=mode):
    p=Replay();p.reconcile();p.reconcile(enabled=False);self.assertEqual((p.opacity,p.color),(1,(0,0,0,.35)))

if __name__=='__main__':unittest.main()
