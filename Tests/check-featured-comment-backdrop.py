"""Non-compiled evidence ONLY: source contracts + independent Python model.
The model does NOT execute Objective-C, UIKit, Logos, or prove native behavior.
Usage: python3 -B Tests/check-featured-comment-backdrop.py [source-root]
"""
from pathlib import Path
import re
import sys
import unittest

P = Path(sys.argv.pop(1)) if len(sys.argv) > 1 and not sys.argv[1].startswith('-') else Path(__file__).resolve().parents[1]
def read(name):
    path = P / name
    return path.read_text() if path.exists() else ''
S = read('Sources/KS999FeaturedCommentBackdrop.m')
H = read('Hooks/KS999ViewportHooks.xm')
B = read('Sources/KS999BottomBar.m')

class SourceContracts(unittest.TestCase):
    def test_optional_entry_orig_once_and_core_independent(self):
        body = H.partition('%hook KS999KwaiFeaturedCommentDetail\n')[2].partition('%end')[0]
        self.assertEqual(body.count('- (void)setIsVideoZoomingModeUsed:(BOOL)zooming'), 1)
        self.assertEqual(body.count('%orig(zooming)'), 1)
        self.assertIn('ks999_runFeaturedCommentTransition(self, zooming, ^{ %orig(zooming); });', body)
        self.assertIn('"v20@0:8B16"', H)
        for item in ('method_getNumberOfArguments', 'method_getReturnType', 'method_getArgumentType', '@encode(BOOL)', '@encode(SEL)', '@encode(id)', '@encode(void)'):
            self.assertIn(item, H)
        self.assertEqual(H.count('%init(KS999ViewportFeaturedComment,'), 1)
        result = H.rpartition('return cube &&')[2]
        self.assertNotIn('featuredComment', result)

    def test_color_timing_and_no_late_gate(self):
        body = S.partition('void ks999_runFeaturedCommentTransition(')[2].partition('void ks999_refreshFeaturedCommentBackdrops(')[0]
        self.assertIn('!wasZooming && !s.opened &&', body)
        capture = body.partition('UIColor *idle = before.host.backgroundColor;')[2].partition('if (nativeUpdate) nativeUpdate();')[0]
        self.assertIn('if (!s.yielded)', capture)
        self.assertLess(capture.index('if (!s.yielded)'), capture.index('s.idleColor=idle'))
        self.assertIn('![before.detail isInCommentVideoZoomingMode]', body)
        self.assertIn('UIColor *idle = before.host.backgroundColor;', body)
        restore = body.index('ks999_backdropRestore(s);')
        native = body.index('if (nativeUpdate) nativeUpdate();', body.index('BOOL wasZooming'))
        self.assertLess(restore, native)
        self.assertGreater(body.index('ks999_backdropApply(s);'), native)
        self.assertIn('!zooming && wasZooming && s.opened', body)
        self.assertNotRegex(S, r'(?:bar\.hidden|bar\.isHidden|\[.*isShowingComments\])')

    def test_binding_identity_and_narrow_media_scope(self):
        same = S.partition('static BOOL ks999_backdropSameBinding(')[2].partition('static void ks999_backdropPut(')[0]
        for name in ('detail','selected','root','rootView','bar','barParent','page','parent','host','hostParent','media','table','cell','photo','config','model','feed','window'):
            self.assertIn(f'a.{name} == b.{name}', same)
        for check in ('root.selectedVC != selected', 'bar.rootVC != root', 'media.superview != host', '[photo viewModel] != model', '[model feed] != feed', '[feed kIsAd]', '[photo useDuoContentLayout]', '[photo useAdPhotoLayout]', '[photo useProfileStateLayout]', 'detail.isInZoomInCleanScreenMode', 'candidate != cell', 'matches != 1', 'ks999_backdropUnpresented(detail)'):
            self.assertIn(check, S)
        self.assertNotRegex(S, r'CGRectEqualToRect|media\.frame|media\.bounds|useSimplifyAdapt')

    def test_receiver_transactions_and_physical_restore(self):
        self.assertNotIn('ks999_featuredTransitionGeneration', S)
        self.assertIn('KS999FeaturedCommentTransaction', S)
        self.assertIn('transaction.depth && transaction.target == zooming', S)
        self.assertIn('generation != transaction.generation', S)
        body = S.partition('BOOL wasZooming')[2]
        self.assertLess(body.index('if (nativeUpdate) nativeUpdate();'), body.index('generation !='))
        self.assertLess(body.index('generation !='), body.index('ks999_backdropApply(s);'))
        owns = S.partition('static BOOL ks999_backdropOwnsResource(')[2].partition('static void ks999_backdropRetire(')[0]
        resource = S.partition('static BOOL ks999_backdropCurrentResource(')[2].partition('static BOOL ks999_backdropOwnsResource(')[0]
        for token in ('s.page.superview == s.parent', 's.page.window == s.window', 'objc_getAssociatedObject(s.page, &ks999_featuredBackdropKey) == s'):
            self.assertIn(token, resource)
        for token in ('!s.yielded', 'ks999_backdropCurrentResource(s)', 'ks999_backdropColorEqual(s.page, s.page.backgroundColor, s.appliedColor)'):
            self.assertIn(token, owns)
        self.assertNotIn('SameBinding', owns)
        self.assertNotIn('s.binding.model', owns)
        self.assertIn('CGColorCreateCopyByMatchingToColorSpace', S)
        self.assertIn('resolvedColorWithTraitCollection:traits', S)
        self.assertNotIn('[a isEqual:b]', S)

    def test_rejected_open_busy_capture_and_pending_cleanup(self):
        self.assertIn('captured && ![after.detail isVideoZoomingModeUsed]', S)
        self.assertIn('s.captureGeneration == generation', S)
        self.assertIn('![before.detail updatingContentLayout]', S)
        binding = S.partition('static KS999FeaturedCommentBinding *ks999_backdropBinding(')[2].partition('static BOOL ks999_backdropSameBinding(')[0]
        self.assertNotIn('updatingContentLayout', binding)
        self.assertIn('@"updatingContentLayout"] containsObject:name]', S)
        self.assertNotIn('hasPrefix:', S)
        self.assertIn('ks999_featuredCleanupPending = YES;', S)
        self.assertIn('ks999_backdropFinishTransition(controller, transaction, entryBinding);', S)
        finish = S.partition('static void ks999_backdropFinishTransition(')[2].partition('void ks999_runFeaturedCommentTransition(')[0]
        for token in ('if (!transaction.depth)', 'ks999_backdropSameBinding(entryBinding, settled)', 'ks999_backdropSameBinding(s.binding, settled)', '[settled.detail isVideoZoomingModeUsed]', 'ks999_backdropRestore(s)', 's.opened = YES'):
            self.assertIn(token, finish)
        self.assertNotIn('ks999_backdropApply(', finish)
        self.assertNotIn('host.backgroundColor', finish)
        retire = S.partition('void ks999_retireFeaturedCommentBackdrop(')[2]
        self.assertIn('ks999_refreshFeaturedCommentBackdrops();', retire)
        self.assertNotIn('ks999_backdropRetire(s)', retire)

    def test_new_getters_abi_not_only_responds(self):
        getter = S.partition('static BOOL ks999_backdropHas(')[2].partition('static KS999FeaturedCommentBinding *ks999_backdropBinding(')[0]
        for token in ('method_getNumberOfArguments(method) != 2', 'method_getReturnType', 'method_getArgumentType', '@encode(id)', '@encode(SEL)', '@encode(BOOL)', '@encode(unsigned long long)'):
            self.assertIn(token, getter)
        self.assertNotIn('respondsToSelector', getter)
        self.assertNotIn('cubePageId', S)
        self.assertIn('if (s.yielded) return;', S)

    def test_single_writer_refresh_only_cleanup_and_old_path_kept(self):
        self.assertEqual(len(re.findall(r'\bpage\.backgroundColor\s*=', S)), 1)
        refresh = S.partition('void ks999_refreshFeaturedCommentBackdrops(')[2]
        self.assertNotIn('host.backgroundColor', refresh)
        self.assertNotIn('ks999_backdropApply(', refresh)
        self.assertIn('ks999_refreshFeaturedCommentBackdrops();', B)
        self.assertIn('ks999_retireFeaturedCommentBackdrop(self);', H)
        self.assertGreaterEqual(H.count('ks999_refreshFeaturedCommentBackdrops();'), 3)
        self.assertIn('ks999_updateDetailBottom(self, NO, ^{ %orig(showing); });', read('Hooks/KS999FollowDetailHooks.xm'))
        self.assertNotRegex(S, r'\.(?:frame|bounds|transform|hidden|alpha|isVideoZoomingModeUsed)\s*=(?!=)')
        self.assertNotRegex(S, r'dispatch_after|dispatch_async|NSTimer|CADisplayLink|layoutIfNeeded|setNeedsLayout|colorWithRed|0x[0-9a-fA-F]{6}')
        self.assertNotRegex(H, r'%hook (?:UIView|CALayer)\b')

# Independent models: neither version executes Objective-C/UIKit. --legacy-model
# reproduces the reviewed r1 depth paths; default models the receiver-scoped fix.
class Coordinator:
    def __init__(self):
        self.depth=0; self.pending=False; self.states=[]; self.generation=0
    def finish(self):
        self.depth-=1
        if not self.depth and self.pending:
            self.pending=False
            for state in self.states: state.reconcile()

class Model:
    def __init__(self, coordinator=None):
        self.engine=coordinator or Coordinator(); self.engine.states.append(self)
        self.binding='A'; self.physical=('page','parent','window'); self.lease_physical=self.physical
        self.color='native'; self.baseline='native'; self.idle=None
        self.opened=False; self.owned=False; self.yielded=False; self.zoom=False
        self.enabled=True; self.busy=False; self.selected=True; self.visible=True
        self.generation=0; self.depth=0; self.target=False; self.capture_generation=0
        self.orig=0; self.writes=0; self.restores=0
    def eligible(self):
        return self.enabled and self.binding=='A' and self.selected and self.visible
    def restore(self):
        if self.owned and not self.yielded and self.physical==self.lease_physical and self.color==self.idle:
            self.color=self.baseline; self.restores+=1
        self.owned=False
    def retire(self):
        self.restore(); self.opened=False; self.idle=None
    def reconcile(self):
        if not self.eligible(): self.retire()
    def refresh(self):
        if self.engine.depth: self.engine.pending=True
        else:
            for state in self.engine.states: state.reconcile()
    def disappear(self):
        self.refresh()  # a lifecycle notification is not itself an exit
    def native(self,new,callback):
        self.orig+=1; self.zoom=new
        if callback: callback(self)
    def transition(self,new,host='idle',callback=None):
        duplicate=self.depth and self.target==new
        if not duplicate: self.generation+=1
        token=self.generation; previous=self.target
        self.depth+=1; self.target=new; self.engine.depth+=1
        try:
            if duplicate:
                self.native(new,callback); return
            before,was=self.binding,self.zoom; captured=False
            if new and self.eligible():
                if self.owned and (self.physical!=self.lease_physical or self.color!=self.idle): self.yielded=True
                self.restore()
                if not was and not self.opened and not self.yielded and not self.busy:
                    self.idle=host; self.opened=True; captured=True; self.capture_generation=token
            self.native(new,callback)
            if token!=self.generation:
                if captured and self.capture_generation==token and self.opened and not self.zoom:
                    self.opened=False; self.idle=None
                self.engine.pending=True; return
            if before!=self.binding or not self.eligible(): self.retire(); return
            if new and captured and not self.zoom and self.capture_generation==token:
                self.opened=False; self.idle=None
            if not new and was and self.opened and not self.zoom:
                self.opened=False
                if self.yielded or self.color!=self.baseline: self.yielded=True; return
                self.color=self.idle; self.owned=True; self.writes+=1
        finally:
            self.depth-=1; self.target=previous
            if not self.depth and before==self.binding and self.eligible() and self.zoom:
                if self.owned and (self.physical!=self.lease_physical or self.color!=self.idle):
                    self.yielded=True
                self.restore()
                if not self.yielded and self.idle is not None and self.color==self.baseline:
                    self.opened=True
            self.engine.finish()

class LegacyModel(Model):
    """Reviewed r1: global generation/depth, no refused-open/busy rollback."""
    def transition(self,new,host='idle',callback=None):
        self.engine.generation+=1; token=self.engine.generation
        if self.engine.depth:
            self.native(new,callback); return
        self.engine.depth+=1
        try:
            before,was=self.binding,self.zoom
            if new:
                self.restore()
                if not was and not self.opened and not self.yielded:
                    self.idle=host; self.opened=True
            self.native(new,callback)
            if token!=self.engine.generation or before!=self.binding or not self.eligible():
                self.retire(); return
            if not new and was and self.opened and not self.zoom:
                self.opened=False
                if self.yielded or self.color!=self.baseline: self.yielded=True; return
                self.color=self.idle; self.owned=True; self.writes+=1
        finally: self.engine.depth-=1
    def refresh(self):
        if self.engine.depth: return
        self.reconcile()
    def disappear(self):
        if not self.engine.depth: self.retire()

if '--legacy-model' in sys.argv:
    sys.argv.remove('--legacy-model'); Model=LegacyModel

class IndependentModel(unittest.TestCase):
    def test_early_close_still_hidden_showing_and_short_horizontal_media(self):
        m=Model(); m.transition(True, 'idle-semantic-color'); m.transition(False, 'black')
        self.assertEqual((m.color,m.writes,m.orig), ('idle-semantic-color',1,2))
    def test_duplicate_true_black_does_not_resample_and_next_open_restores(self):
        m=Model(); m.transition(True); m.transition(True,'black'); m.transition(False,'black')
        self.assertEqual((m.color,m.writes), ('idle',1))
        m.transition(True,'idle-next'); self.assertEqual((m.color,m.restores),('native',1))
    def test_false_without_capture_and_duplicate_false(self):
        m=Model(); m.zoom=True; m.transition(False); self.assertEqual(m.writes,0)
        m=Model(); m.transition(True); m.transition(False); m.transition(False); self.assertEqual(m.writes,1)
    def test_foreign_color_yield_no_reacquire(self):
        m=Model(); m.transition(True); m.color='foreign'; m.transition(False)
        m.transition(True,'black'); m.transition(False)
        self.assertEqual((m.color,m.writes,m.restores),('foreign',0,0))
    def test_rebind_after_apply_reclaims_same_physical_page(self):
        m=Model(); m.transition(True); m.transition(False); m.binding='B'; m.refresh()
        self.assertEqual((m.color,m.restores,m.writes),('native',1,1))
    def test_reparent_or_new_window_never_restores(self):
        for physical in [('page','other-parent','window'),('page','parent','other-window')]:
            m=Model(); m.transition(True); m.transition(False); m.physical=physical; m.binding='B'; m.refresh()
            self.assertEqual(m.restores,0)
    def test_setting_off_and_browse_leave(self):
        m=Model(); m.transition(True); m.transition(False); m.enabled=False; m.refresh()
        self.assertEqual((m.color,m.restores),('native',1))
    def test_orig_rebind_cannot_apply_old_idle(self):
        m=Model(); m.transition(True); m.transition(False,callback=lambda s:setattr(s,'binding','B'))
        self.assertEqual(m.writes,0)
    def test_orig_recursive_reopen_even_same_end_state_invalidates_outer(self):
        m=Model(); m.transition(True); inner_writes=[]
        def reenter(s):
            s.transition(True,callback=lambda inner:inner.transition(False))
            inner_writes.append(s.writes)
        m.transition(False,callback=reenter)
        # The latest legitimate inner close may commit; the stale outer close
        # must not add a second write after the exact same final zoom state.
        self.assertEqual((inner_writes,m.writes,m.orig),([1],1,4))
    def test_semantically_equal_color_restores_not_pointer_identity(self):
        class Color(str): pass
        m=Model(); m.transition(True); m.transition(False)
        m.color=Color('idle'); self.assertIsNot(m.color,m.idle)
        m.restore(); self.assertEqual((m.color,m.restores),('native',1))
    def test_yield_tombstone_survives_rebind_and_color_reappearance(self):
        m=Model(); m.transition(True); m.color='foreign'; m.transition(False)
        m.binding='B'; m.refresh(); m.binding='A'
        m.transition(True); m.transition(False)
        self.assertEqual((m.color,m.writes),('foreign',0))
        m.color='idle'; m.owned=True; m.idle='idle'; m.restore()
        self.assertEqual(m.restores,0)
    def test_false_false_never_samples_host(self):
        m=Model(); m.transition(False,'black')
        self.assertEqual((m.idle,m.writes,m.orig),(None,0,1))
    def test_model_frame_growth_does_not_release_lease(self):
        m=Model(); m.transition(True); m.transition(False); m.refresh()
        self.assertEqual((m.color,m.restores),('idle',0))

    def test_outer_native_settles_open_after_inner_close(self):
        m=Model()
        def settle_open(state):
            state.transition(False)
            state.zoom=True
        m.transition(True,callback=settle_open)
        self.assertEqual((m.zoom,m.color,m.opened,m.owned,m.writes,m.restores),
                         (True,'native',True,False,1,1))
        m.transition(False)
        self.assertEqual((m.color,m.writes),('idle',2))

    def test_outer_settled_open_cannot_restore_foreign_or_rebound_page(self):
        for mutation in ('foreign','parent','window'):
            m=Model()
            def settle_open(state):
                state.transition(False)
                if mutation=='foreign': state.color='foreign'
                elif mutation=='window': state.physical=('page','parent','new-window')
                else: state.physical=('page','new-parent','window')
                state.zoom=True
            m.transition(True,callback=settle_open)
            self.assertEqual(m.restores,0)
            self.assertEqual(m.color,'foreign' if mutation=='foreign' else 'idle')

    def test_receiver_duplicate_true_nested_keeps_capture(self):
        m=Model(); m.transition(True,callback=lambda s:s.transition(True,'black')); m.transition(False)
        self.assertEqual((m.color,m.writes,m.orig),('idle',1,3))
    def test_unrelated_receiver_nested_is_independent(self):
        a=Model(); b=Model(a.engine)
        a.transition(True,callback=lambda s:b.transition(True,'B-idle'))
        a.transition(False); b.transition(False)
        self.assertEqual((a.writes,a.color,b.writes,b.color),(1,'idle',1,'B-idle'))
    def test_opposite_reopen_invalidates_old_close_keeps_valid_idle(self):
        m=Model(); m.transition(True)
        m.transition(False,callback=lambda s:s.transition(True,'black'))
        self.assertEqual((m.writes,m.opened),(0,True))
        m.transition(False); self.assertEqual((m.color,m.writes),('idle',1))
    def test_rejected_open_can_capture_changed_idle_next_time(self):
        m=Model(); m.transition(True,'old',callback=lambda s:setattr(s,'zoom',False))
        self.assertFalse(m.opened)
        m.transition(True,'new'); m.transition(False)
        self.assertEqual((m.color,m.orig),('new',3))
    def test_busy_open_not_captured_then_stable_open_works(self):
        m=Model(); m.busy=True; m.transition(True,'black'); m.transition(False)
        self.assertEqual(m.writes,0)
        m.busy=False; m.transition(True,'stable'); m.busy=True; m.transition(False)
        self.assertEqual((m.color,m.writes),('stable',1))
    def test_temporary_disappear_keeps_open_capture(self):
        m=Model(); m.transition(True); m.disappear(); m.transition(False)
        self.assertEqual((m.color,m.writes),('idle',1))
    def test_exit_or_settingoff_inside_orig_drains_pending_finally(self):
        for flag in ('selected','enabled'):
            m=Model(); m.transition(True); m.transition(False)
            def leave(s):
                setattr(s,flag,False); s.disappear(); s.refresh()
                self.assertTrue(s.opened)
            m.transition(True,callback=leave)
            self.assertFalse(m.opened); self.assertIsNone(m.idle)
            self.assertFalse(m.engine.pending)
    def test_other_receivers_orig_exit_request_cleans_existing_owned_page(self):
        a=Model(); a.transition(True); a.transition(False)
        b=Model(a.engine)
        def exit_a(unrelated):
            a.selected=False; a.disappear(); a.refresh()
            self.assertTrue(a.owned)  # defer until outermost native return
        b.transition(True,'B-idle',callback=exit_a)
        self.assertEqual((a.owned,a.color,a.restores),(False,'native',1))
        self.assertFalse(a.engine.pending)
    def test_duplicate_true_reentrant_temporary_disappear_is_deferred(self):
        m=Model()
        m.transition(True,callback=lambda s:s.transition(True,callback=lambda inner:inner.disappear()))
        m.transition(False); self.assertEqual(m.writes,1)

if __name__ == '__main__':
    unittest.main(verbosity=2)
