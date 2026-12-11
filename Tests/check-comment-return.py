"""Comment-return source contracts and independent gate replay; not UIKit execution."""
from pathlib import Path
import re,sys,unittest
P=Path(sys.argv.pop(1)) if len(sys.argv)>1 and not sys.argv[1].startswith('-') else Path(__file__).resolve().parents[1]
S=(P/'Sources/KS999DetailCanvas.m').read_text();D=(P/'Headers/KS999FollowDetail.h').read_text()
H=(P/'Hooks/KS999FollowDetailHooks.xm').read_text()
IDLE=S.partition('static BOOL ks999_detailInputIdle(')[2].partition('static void ks999_detailReconcileBar(')[0]

class CommentReturnContracts(unittest.TestCase):
 def test_slide_visibility_setter_reconciles_through_existing_coordinator(self):
  signature='- (void)setIsShowingSlideCommentView:(BOOL)showing {'
  self.assertEqual(H.count(signature),1)
  body=H.partition(signature)[2].partition('\n}')[0]
  self.assertIn('ks999_updateDetailBottom(self, NO, ^{ %orig(showing); });',body)
  self.assertEqual(H.count('ks999_updateDetailBottom(self, NO, ^{ %orig(showing); });'),1)
  update_body=S.partition('void ks999_updateDetailBottom(')[2].partition('void ks999_updateDetailInput(')[0]
  self.assertLess(update_body.index('if (nativeUpdate) nativeUpdate();'),update_body.index('ks999_detailReconcileBar(component);'))
  self.assertNotIn('setCommentPanelOpenning:',H)
 def test_slide_visibility_setter_abi_is_checked_before_hook_install(self):
  self.assertIn('static BOOL ks999_followBoolSetter(Method method)',H)
  self.assertIn('method_getNumberOfArguments(method) != 3',H)
  self.assertIn('strcmp(type, @encode(id)) != 0',H)
  self.assertIn('strcmp(type, @encode(SEL)) != 0',H)
  self.assertIn('strcmp(type, @encode(BOOL)) == 0',H)
  self.assertIn('class_getInstanceMethod(bottom, @selector(setIsShowingSlideCommentView:))',H)
  self.assertIn('if (ks999_followBoolSetter(slideCommentSetter)) {',H)
  self.assertIn('%init(KS999FollowDetailCommentClose, KS999KwaiDetailBottomCommentClose = bottom);',H)
  self.assertNotIn('!ks999_followBoolSetter(slideCommentSetter)',H)
  main_guard=H.partition('if (!photo ||')[2].partition('return NO;')[0]
  self.assertNotIn('slideCommentSetter',main_guard)
  self.assertNotIn('setIsShowingSlideCommentView:',main_guard)
  self.assertLess(H.index('%init(KS999FollowDetailMedia'),H.index('if (ks999_followBoolSetter(slideCommentSetter))'))
 def test_no_competing_hook_or_latched_comment_flag(self):
  self.assertNotRegex(H,r'%hook (?:UIView|CALayer)\b|setCommentPanelOpenning:')
  self.assertEqual(H.count('setIsShowingSlideCommentView:'),2)
 def test_old_notification_latch_not_used_as_live_display_state(self):
  self.assertNotIn('c.commentPanelOpenning',IDLE)
  self.assertNotIn('BOOL commentPanelOpenning;',D)
  self.assertIn('!c.isShowingSlideCommentView',IDLE)
 def test_resolve_real_page_and_detail_owner(self):
  for t in ('KS999KwaiDetailBottom *c','KS999KwaiCommentInput *fake',
            'c.currentViewController != page','c.detailViewController',
            'detail.parentViewController == page','detail.layoutConfig == page.layoutConfig',
            'host.window == page.viewIfLoaded.window'):
   self.assertIn(t,IDLE)
  self.assertIn('UIViewController *currentViewController;',D)
  self.assertIn('KS999KwaiFollowDetail *detailViewController;',D)
  self.assertLess(IDLE.index('ks999_detailClass(detail,"KSTabBarNewSlideFeedViewController")'),IDLE.index('UIView *host = detail.viewIfLoaded;'))
 def test_optional_owner_getters_checked_not_assumed(self):
  for t in ('@selector(currentViewController)','@selector(detailViewController)',
            'class_getInstanceMethod(object_getClass(c),ownerGetters[i])',
            'method_getNumberOfArguments(method) != 2','method_getReturnType(method,result,sizeof(result))',
            "if (result[0] != '@') return NO;"):
   self.assertIn(t,IDLE)
 def test_active_comment_keyboard_voice_and_transition_still_native(self):
  for t in ('!c.isShowingSlideCommentView','!fake.isCommentPanelScene','!fake.isVoiceInputState',
            '![fake isFirstResponder]','![detail isInCommentVideoZoomingMode]',
            '![detail isVideoZoomingModeUsed]','!detail.isInZoomInCleanScreenMode',
            '!detail.presentedViewController','!detail.updatingContentLayout'):
   self.assertIn(t,IDLE)
 def test_same_existing_coordinator_and_writers(self):
  self.assertEqual(S.count('static BOOL ks999_detailInputIdle('),1)
  self.assertIn('!ks999_detailInputIdle(page,c,fake)',S)
  self.assertEqual(S.count('static void ks999_detailReconcileBar('),1)
  self.assertIn('ks999_detailRestoreBar(c);return;',S)
  self.assertNotRegex(H,r'%hook (?:UIView|CALayer)\b|setCommentPanelOpenning:')
  self.assertEqual(H.count('%orig'),10)
  self.assertEqual(H.count('setIsShowingSlideCommentView:'),2)
 def test_no_business_flag_or_geometry_repair_in_predicate(self):
  self.assertNotRegex(IDLE,r'(?:commentPanelOpenning|isShowingSlideCommentView|isCommentPanelScene|isVoiceInputState|frame|bounds|contentOffset)\s*=(?!=)')
  self.assertNotRegex(IDLE,r'ks999_detailCurrentDetail\(|ks999_detailBinding\(|resetComponentFrame|performSelector|dispatch_after|NSTimer|setBackgroundColor:|setHidden:')
 def test_gate_does_not_depend_on_player_fill_or_media_type(self):
  self.assertNotRegex(IDLE,r'photoComponent|photoLayoutInfo|useSimplifyAdapt|isFullScreenAdapted|isVideo\b|isImage\b')

# Executable policy oracle only. source_gate additionally checks the legacy
# production predicate still present in the supplied source, exposing the old bug.
LIVE=('slide','scene','voice','first','comment_zoom','video_zoom','clean','presented','updating')
def facts(**kw):
 f=dict.fromkeys(LIVE,False);f.update(owners=True,abi=True,opening=True);f.update(kw);return f
def expected_idle(f):return f['owners'] and f['abi'] and not any(f[k] for k in LIVE)
def source_gate(f):
 ok=expected_idle(f)
 return ok and (not f['opening'] if 'c.commentPanelOpenning' in IDLE else True)

class CommentGateReplay(unittest.TestCase):
 def test_observed_close_with_open_notification_latched(self):
  # Runtime seq43: slide becomes false; seq45/49 updates with opening still true.
  f=facts();self.assertTrue(source_gate(f),'closed visibility should pass despite the stale notification latch')
 def test_real_opening_transition_and_visible_panel_remain_excluded(self):
  for key in LIVE:
   with self.subTest(active=key):self.assertFalse(source_gate(facts(**{key:True})))
 def test_open_to_closed_replay_keeps_original_latch_unchanged(self):
  f=facts(comment_zoom=True,video_zoom=True,slide=True)
  self.assertFalse(source_gate(f))
  f['comment_zoom']=False;f['video_zoom']=False;self.assertFalse(source_gate(f))
  f['slide']=False;self.assertTrue(source_gate(f));self.assertTrue(f['opening'])
 def test_repeated_return_not_dependent_on_native_resetting_latch(self):
  f=facts()
  for _ in range(3):
   f['comment_zoom']=True;f['slide']=True;self.assertFalse(source_gate(f))
   f['comment_zoom']=False;f['slide']=False;self.assertTrue(source_gate(f))
   self.assertTrue(f['opening'])
 def test_unrelated_page_rebound_component_and_missing_abi_are_rejected(self):
  self.assertFalse(source_gate(facts(owners=False)));self.assertFalse(source_gate(facts(abi=False)))
 def test_clear_latch_closed_state_also_allowed(self):
  self.assertTrue(source_gate(facts(opening=False)))
 def test_keyboard_and_voice_exit_then_normal_browsing(self):
  f=facts(voice=True);self.assertFalse(source_gate(f));f['voice']=False;self.assertTrue(source_gate(f))
  f['first']=True;self.assertFalse(source_gate(f));f['first']=False;self.assertTrue(source_gate(f))

if __name__=='__main__':unittest.main()
