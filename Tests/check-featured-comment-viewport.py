"""Source contracts and independent event model ONLY; not UIKit runtime proof.
Use --baseline REV to show that the pre-fix source lacks the new wiring.
"""
from pathlib import Path
import re
import subprocess
import sys
import unittest
P = Path(__file__).resolve().parents[1]
REV = None
if '--baseline' in sys.argv:
    i = sys.argv.index('--baseline'); REV = sys.argv[i+1]; del sys.argv[i:i+2]
def read(name):
    return subprocess.check_output(['git','show',f'{REV}:{name}'],cwd=P).decode() if REV else (P/name).read_text()
V=read('Sources/KS999Viewports.m'); C=read('Sources/KS999FeaturedCommentBackdrop.m')
H=read('Sources/KS999FeaturedCommentBackdrop.h'); L=read('Hooks/KS999ViewportHooks.xm')
def section(text, begin, end):
    return text.partition(begin)[2].partition(end)[0]
class Contracts(unittest.TestCase):
    def test_one_optional_hook_and_no_new_ui_writer(self):
        hook=section(L,'%hook KS999KwaiFeaturedCommentDetail','%end')
        self.assertEqual(hook.count('%orig(zooming)'),1)
        self.assertEqual(L.count('%init(KS999ViewportFeaturedComment,'),1)
        expand=section(V,'static BOOL ks999_expandFeed(', 'static void ks999_restoreFeed(')
        self.assertEqual(expand.count('record.config.browseVCSize = record.appliedSize;'),1)
        self.assertIn('ks999_resizeFeed(record.owner, record.table, record.appliedSize, close);',expand)
        self.assertNotRegex(expand,r'\.frame\s*=|\.bounds\s*=|setHidden:|backgroundColor\s*=')
    def test_open_captures_but_does_not_write_layout(self):
        body=section(V,'KS999FeaturedCommentViewportClose *ks999_captureFeaturedCommentViewport(', 'static BOOL ks999_expandFeed(')
        self.assertIn('ks999_commentCloseFits(state, close, KS999CommentExpanded)',body)
        self.assertNotRegex(body,r'browseVCSize\s*=|ks999_resizeFeed\(|ks999_expandFeed\(')
        self.assertIn('current.openSequence == sequence',C)
        self.assertIn('ks999_backdropSameBinding(before, ks999_backdropBinding(receiver, NO))',C)
        self.assertIn('requireEnabled && !ks999_isBottomBarTransparentEnabled()',C)
        self.assertEqual(C.count('ks999_backdropBinding(controller, YES)'),3)
        fits=section(V,'static BOOL ks999_commentCloseFits(KS999ViewportState *state, KS999FeaturedCommentViewportClose *close,\n                                   KS999CommentViewportPhase phase) {','KS999FeaturedCommentViewportClose *ks999_captureFeaturedCommentViewport(')
        self.assertIn('!ks999_isBottomBarTransparentEnabled()',fits)
    def test_three_phase_commit_and_real_readback(self):
        body=section(V,'static BOOL ks999_expandFeed(', 'static void ks999_restoreFeed(')
        self.assertTrue(body, 'Missing unique full-height commit')
        positions=[body.index(x) for x in ('KS999CommentClipped','record.config.browseVCSize =',
                                           'KS999CommentConfigured','ks999_resizeFeed(', 'KS999CommentExpanded')]
        self.assertEqual(positions,sorted(positions))
        self.assertIn('ks999_featuredCommentViewportFits(',V)
        self.assertIn('configured = record.nativeSize;',V)
    def test_settled_outer_return_not_color_ownership(self):
        body=section(C,'void ks999_runFeaturedCommentTransition(', 'void ks999_refreshFeaturedCommentBackdrops(')
        self.assertIn('nativeCompleted = YES;',body)
        self.assertLess(body.index('nativeCompleted = YES;'),body.index('if (!s) return;'))
        finish=body.rpartition('transaction.depth--;')[2]
        self.assertIn('if (!transaction.depth)',finish)
        self.assertIn('if (!nativeCompleted)',finish)
        self.assertIn('ks999_finishFeaturedCommentViewportClose(transaction.viewport);',finish)
        self.assertNotIn('s.opened',finish)
    def test_shared_weak_identity(self):
        self.assertEqual((H+C).count('@interface KS999FeaturedCommentBinding : NSObject'),1)
        for field in ('model','feed','window','cell','table','config','host','media'):
            self.assertRegex(H,rf'@property \(nonatomic, weak\).*\b{field};')
        self.assertIn('KS999FeaturedCommentBinding *binding;',V)
        self.assertIn('objc_getAssociatedObject(b.table, &ks999_feedViewportKey) != record',V)
    def test_hide_permission_expires_and_controls_use_same_scope(self):
        body=section(V,'static void ks999_updateViewport(', 'void ks999_finishFeaturedViewportLayout(')
        self.assertIn('CGRectIsNull(strip) && bar.hidden &&',body)
        self.assertIn('ks999_commentCloseFits(state, close, KS999CommentExpanded)',body)
        self.assertIn('if (!holdingClose && state.commentClose == close) state.commentClose = nil;',body)
        controls=section(V,'static KS999FeedViewport *ks999_expandedFeedForHost(', 'CGFloat ks999_livePreviewViewportExtensionForHost(')
        self.assertIn('close.binding.host == host',controls)
        self.assertIn('KS999CommentExpanded',controls)
    def test_rejection_uses_existing_restore_and_no_new_timer_or_scan(self):
        body=section(V,'void ks999_finishFeaturedCommentViewportClose(', 'static void ks999_updateViewport(')
        self.assertIn('if (!accepted && state.commentClose == close)',body)
        self.assertIn('ks999_restoreFeed(state, close.record.owner);',body)
        self.assertIn('state.updating = NO;',body)
        self.assertNotRegex(body,r'dispatch_|subviews|cellsOnTableView|childViewControllers')
        self.assertIn('(!close || (close.current && close.current()))',V)
        self.assertIn('state.updating || close.attempted ||',body)
        self.assertLess(body.index('close.attempted = YES;'),body.index('ks999_expandFeed('))

class Replay:
    """Independent state projection; NOT execution of Objective-C or UIKit."""
    def __init__(self):
        self.sequence=0; self.card='A'; self.saved=None; self.size=852; self.media=852
        self.enabled=True; self.comment=False; self.writes=0; self.attempted=False
    def open(self):
        self.sequence+=1
        self.attempted=False
        self.saved=(self.sequence,self.card) if self.size==852 and self.enabled else None
        self.comment=True; self.size=769
    def close(self,accept=True,reflow=True):
        if accept: self.comment=False
        valid=self.enabled and not self.comment and self.saved==(self.sequence,self.card) and self.media==852
        if valid and self.size==769 and not self.attempted:
            self.attempted=True
            self.writes+=1; self.size=852 if reflow else 769
        return valid
class IndependentEvents(unittest.TestCase):
    def test_recorded_closes_and_repeat(self):
        for _ in range(2):
            r=Replay();r.open();r.close();r.close();self.assertEqual((r.size,r.writes),(852,1))
    def test_switch_card_does_not_borrow_capture(self):
        r=Replay();r.open();r.card='B';r.close();self.assertEqual(r.writes,0)
    def test_old_generation_cannot_finish_new_open(self):
        r=Replay();r.open();old=r.saved;r.close();r.open();r.saved=old;r.close();self.assertEqual(r.writes,1)
    def test_refused_close_or_option_off_does_not_expand(self):
        r=Replay();r.open();r.close(accept=False);self.assertEqual(r.writes,0)
        r=Replay();r.open();r.enabled=False;r.close();self.assertEqual(r.writes,0)
    def test_foreign_media_and_failed_reflow_are_not_success(self):
        r=Replay();r.open();r.media=800;r.close();self.assertEqual(r.writes,0)
        r=Replay();r.open();r.close(reflow=False);self.assertEqual(r.size,769)
        r.close();self.assertEqual((r.size,r.writes),(769,1))
if __name__=='__main__':unittest.main()
