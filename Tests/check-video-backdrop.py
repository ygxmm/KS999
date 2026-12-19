"""Source contracts plus the production C predicate for the video backdrop.

No UIKit runtime claim: the device behaviour is validated separately.
"""
from pathlib import Path
import re
import subprocess
import tempfile
import unittest

P = Path(__file__).resolve().parents[1]
HOOK = (P / 'Hooks/KS999ViewportHooks.xm').read_text()
IMPL = (P / 'Sources/KS999VideoBackdrop.m').read_text()
HEADER = (P / 'Headers/KS999VideoBackdropPolicy.h').read_text()
BAR = (P / 'Sources/KS999BottomBar.m').read_text()


class VideoBackdropContract(unittest.TestCase):
    def test_private_hook_and_optional_abi_gate(self):
        self.assertIn('KSCommentFakeInputViewContainer', HOOK)
        self.assertIn('%hook KS999KwaiVideoBackdrop', HOOK)
        self.assertIn('KS999KwaiVideoBackdrop = cls', HOOK)
        self.assertIn('v20@0:8B16', HOOK)
        self.assertIn('ks999_installVideoBackdropHooks();', HOOK)
        group = HOOK.split('%group KS999VideoBackdrop', 1)[1].split('%group KS999SpeedTipBackground', 1)[0]
        for forbidden in ('%hook UIView', 'setAlpha:', 'setFrame:', 'setBounds:',
                          'dispatch_async', 'NSTimer', 'updateBackgroundColor'):
            self.assertNotIn(forbidden, group + IMPL)

    def test_target_identity_is_read_not_guessed(self):
        for token in ('object_getClass(container) == ks999_videoBackdropClass("KSCommentFakeInputViewContainer")',
                      '"KSGRMPlayProgressView"', 'ks999_videoBackdropProgressFits(overlay, child)',
                      'for (UIResponder *r = page.nextResponder; r; r = r.nextResponder)',
                      '[r isKindOfClass:UIViewController.class]',
                      'ks999_videoBackdropDark(backdrop.backgroundColor)',
                      'f.overlayProgress = ks999_videoBackdropProgressFits(',
                      'ks999_videoBackdropVisible(page, page.window)'):
            self.assertIn(token, IMPL)

    def test_only_the_hidden_transition_clears_the_backdrop(self):
        prepare = IMPL.split('BOOL ks999_videoBackdropPrepare(', 1)[1].split('void ks999_videoBackdropDidApply(', 1)[0]
        self.assertIn('if (!ks999_videoBackdropFacts(container, hidden, &facts)) return NO;', prepare)
        self.assertIn('if (!facts.hidden) {', prepare)
        self.assertIn('if (ks999_videoBackdropColorClear(backdrop.backgroundColor)) return NO;', prepare)
        self.assertIn('state.nativeColor = backdrop.backgroundColor;', prepare)
        self.assertIn('backdrop.backgroundColor = UIColor.clearColor;', prepare)
        self.assertIn('KS999VideoBackdropShouldApply(facts)', IMPL)
        self.assertNotIn('state.nativeColor = nil;\n    state.ownsClear = YES', IMPL)

    def test_restore_keeps_native_color_and_never_foreign_writes(self):
        restore = IMPL.split('static BOOL ks999_videoBackdropRestore(', 1)[1].split('BOOL ks999_videoBackdropPrepare(', 1)[0]
        self.assertIn('KS999VideoBackdropMayRestore(facts)', restore)
        self.assertIn('.sameBackdrop = backdrop && container.superview == backdrop,', restore)
        self.assertIn('.hasNative = state.nativeColor != nil,', restore)
        self.assertIn('backdrop.backgroundColor = state.nativeColor;', restore)
        self.assertIn('if (state.ownsClear) ks999_videoBackdropForget(container, state);', restore)
        refresh = IMPL.split('void ks999_refreshVideoBackdrops(', 1)[1]
        self.assertIn('!ks999_isBottomBarTransparentEnabled() || !container.hidden || !container.window', refresh)
        self.assertIn('ks999_videoBackdropRestore(container, state);', refresh)
        self.assertIn('@catch (__unused NSException *exception)', refresh)

    def test_refresh_is_wired_into_the_existing_toggle_chain(self):
        self.assertIn('ks999_refreshVideoBackdrops();', BAR)
        self.assertIn('ks999_refreshSpeedTipBackgrounds();', BAR)

    def test_host_runs_production_predicates(self):
        with tempfile.TemporaryDirectory(prefix='ks999-video-backdrop-') as temp:
            binary = Path(temp) / 'video-backdrop-policy'
            subprocess.run(['clang', '-std=c11', '-Wall', '-Wextra', '-Werror',
                            '-I', str(P / 'Headers'), str(P / 'Tests/video-backdrop-policy.c'),
                            '-o', str(binary)], check=True)
            subprocess.run([str(binary)], check=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)