"""Gradient source contracts and isolated event replay; not Objective-C/UIKit execution."""
from pathlib import Path
import re, sys, unittest

P = Path(sys.argv.pop(1)) if len(sys.argv)>1 and not sys.argv[1].startswith('-') else Path(__file__).resolve().parents[1]
S = (P/'Sources/KS999DetailCanvas.m').read_text()
H = (P/'Hooks/KS999FollowDetailHooks.xm').read_text()
D = (P/'Headers/KS999FollowDetail.h').read_text()
def body(start, end): return S.partition(start)[2].partition(end)[0]

class GradientContracts(unittest.TestCase):
    def test_target_is_direct_owned_native_gradient(self):
        b=body('static CAGradientLayer *ks999_detailBottomGradient(', 'static BOOL ks999_detailGradientSame(')
        for text in ('view.superview != host','view.window != host.window','ks999_detailClass(view,"KSGradientView")',
                     '[view.layer isKindOfClass:CAGradientLayer.class]','CGAffineTransformIsIdentity(view.transform)',
                     'CGRectGetMaxY(frame),size.height - bottom','frame.size.width,size.width',
                     'frame.size.height > size.height / 3.0','layer.startPoint.y - 1.0','layer.endPoint.y',
                     'colors.count != 2','CGColorGetAlpha(first)','CGColorGetAlpha(last) <= .001','locations.count != 2'):
            self.assertIn(text,b)
        self.assertNotRegex(b,r'\b(?:130|639|769|852)\b|0x16d86ce50')

    def test_single_opacity_writer_is_no_animation_and_deduplicated(self):
        b=body('static void ks999_detailSetGradientOpacity(', 'static void ks999_detailRestoreGradient(')
        self.assertIn('if (!layer || layer.opacity == opacity) return;',b)
        self.assertIn('[CATransaction setDisableActions:YES]',b)
        self.assertIn('@finally { [CATransaction commit]; }',b)
        self.assertEqual(len(re.findall(r'layer\.opacity\s*=(?!=)',S)),1)
        self.assertNotRegex(S,r'(?:layer\.(?:colors|locations|startPoint|endPoint)|view\.(?:frame|bounds|transform))\s*=(?!=)')

    def test_restore_is_owned_and_same_owner_only(self):
        same=body('static BOOL ks999_detailGradientSame(', 'static void ks999_detailSetGradientOpacity(')
        for x in ('property.detail.viewIfLoaded == host','view.superview == host','view.layer == property.layer',
                  'view.window == host.window','host.window == property.window'):
            self.assertIn(x,same)
        restore=body('static void ks999_detailRestoreGradient(', 'static KS999DetailGradientProperty *ks999_detailUpdateGradient(')
        for x in ('property.owned && !property.yielded','ks999_detailGradientSame(property)',
                  'property.layer.opacity == 0.0f','property.nativeOpacity','property.owned = NO;'):
            self.assertIn(x,restore)

    def test_native_color_and_foreign_layout_are_distinct(self):
        b=body('static KS999DetailGradientProperty *ks999_detailUpdateGradient(', 'static void ks999_detailRestoreShade(')
        for x in ('if (layer.opacity == 0.0f) return nil;', 'else if (nativeColorUpdate)',
                  'if (layer.opacity != 0.0f || !property.owned)', 'property.nativeOpacity = layer.opacity;',
                  'else if (property.owned && layer.opacity != 0.0f)', 'property.yielded = YES; property.owned = NO;',
                  'if (property.yielded) return property;', 'ks999_detailSetGradientOpacity(layer,0.0f);'):
            self.assertIn(x,b)

    def test_same_shade_state_and_exit_replaces_old_branch(self):
        self.assertEqual(S.count('static char ks999_detailShadeKey;'),1)
        self.assertEqual(S.count('static void ks999_detailClearShade('),1)
        self.assertIn('state.properties = properties; state.gradients = gradients;',S)
        self.assertIn('for (KS999DetailGradientProperty *property in state.gradients) ks999_detailRestoreGradient(property);',S)
        b=body('static void ks999_detailReconcileShade(', 'void ks999_restoreDetailShades(')
        self.assertIn('else ks999_detailRestoreShade(detail.viewIfLoaded);',b)
        self.assertNotIn('else if (ks999_detailShadeExit',b)
        gate=body('static BOOL ks999_detailShadeClearable(', '// 只认')
        for x in ('ks999_detailShadeExit(detail)','ks999_detailOrdinaryMedia','useDuoContentLayout','useAdPhotoLayout','useProfileStateLayout'):
            self.assertIn(x,gate)

    def test_existing_precise_hook_reused_orig_once(self):
        b=H.partition('- (void)p_applyFixedColorViewBackgroundWithReason:')[2].partition('%end')[0]
        self.assertEqual(b.count('%orig(reason);'),1)
        self.assertIn('ks999_reconcileDetailShadeAfterNativeColor(self);',b)
        self.assertIn('ks999_reconcileDetailShadeAfterNativeColor(UIViewController *detail)',D)
        for x in ('%hook UIView','%hook CALayer','%hook KSGradientView','dispatch_after','NSTimer'):
            self.assertNotIn(x,H)
        self.assertEqual(H.count('%orig'),8)

# Independent executable oracle for the documented ownership rule, not production code.
class Replay:
    def __init__(self, opacity=1.0):
        self.opacity=opacity; self.native=None; self.owned=False; self.yielded=False; self.writes=0
    def write(self,value):
        if self.opacity!=value: self.opacity=value; self.writes+=1
    def restore(self,same=True):
        if self.owned and not self.yielded and same and self.opacity==0:
            self.write(self.native)
        self.owned=False
    def reconcile(self,enabled=True,hit=True,same=True,native=False):
        if not enabled or not hit:
            self.restore(same); return
        if not same: return
        if self.native is None:
            if self.opacity==0: return
            self.native=self.opacity
        elif native:
            if self.opacity!=0 or not self.owned: self.native=self.opacity
            self.yielded=False
        elif self.owned and self.opacity!=0:
            self.yielded=True; self.owned=False
        if self.yielded: return
        if not self.owned and self.opacity==0: return
        self.owned=True; self.write(0)

class OwnershipReplay(unittest.TestCase):
    def test_on_off_restores_native_and_repeated_layout_is_zero_write(self):
        p=Replay(.8); p.reconcile(); self.assertEqual((p.opacity,p.writes),(0,1))
        p.reconcile(); p.reconcile(); self.assertEqual(p.writes,1)
        p.reconcile(enabled=False); self.assertEqual((p.opacity,p.writes),(.8,2))
    def test_enabled_non_target_is_untouched(self):
        p=Replay(); p.reconcile(hit=False); self.assertEqual((p.opacity,p.writes),(1,0))
    def test_native_color_only_update_keeps_original_opacity(self):
        p=Replay(); p.reconcile(); p.reconcile(native=True); p.restore()
        self.assertEqual((p.opacity,p.writes),(1,2))
    def test_native_opacity_update_becomes_new_baseline(self):
        p=Replay(); p.reconcile(); p.opacity=.6; p.reconcile(native=True); p.restore()
        self.assertEqual(p.opacity,.6)
    def test_foreign_layout_write_yields_until_native_event(self):
        p=Replay(); p.reconcile(); p.opacity=.7; p.reconcile(); p.reconcile(); p.restore()
        self.assertEqual((p.opacity,p.writes),(.7,1))
        p.reconcile(native=True); p.restore(); self.assertEqual(p.opacity,.7)
    def test_new_owner_cannot_receive_old_restore(self):
        p=Replay(); p.reconcile(); p.restore(same=False); self.assertEqual((p.opacity,p.writes),(0,1))
    def test_unsupported_modes_exit_and_restore(self):
        for mode in ('off','left-page','ad','panorama','duo','profile','comment-zoom','invalid-bottom'):
            with self.subTest(mode=mode):
                p=Replay(); p.reconcile(); p.reconcile(enabled=False); self.assertEqual(p.opacity,1)
    def test_native_already_transparent_not_acquired(self):
        p=Replay(0); p.reconcile(); p.restore(); self.assertEqual((p.opacity,p.writes,p.native),(0,0,None))

if __name__=='__main__': unittest.main()
