"""Source contracts plus the production C lease rules; UIKit remains device-only."""
from pathlib import Path
import subprocess
import tempfile
import unittest
import re

P = Path(__file__).resolve().parents[1]
HOOK = (P / 'Hooks/KS999ViewportHooks.xm').read_text()
IMPL = (P / 'Sources/KS999SpeedTipBackground.m').read_text()
HEADER = (P / 'Headers/KS999SpeedTipPolicy.h').read_text()
BAR = (P / 'Sources/KS999BottomBar.m').read_text()


class SpeedTipBackgroundContract(unittest.TestCase):
    def test_private_exact_hooks_and_optional_abi_gate(self):
        for token in (
            'KSTabbarPhotoPressControlSpeedTipView',
            'v24@0:8@16',
            'v60@0:8@16@24d32B40B44B48Q52',
            'v16@0:8',
            'KS999KwaiSpeedTip = tip',
            'ks999_installSpeedTipBackgroundHooks();',
        ):
            self.assertIn(token, HOOK)
        self.assertIn('return cube && root && friends && mall && nearby && life && feed && controls && adControls && featuredMedia;', HOOK)
        group = HOOK.split('%group KS999SpeedTipBackground', 1)[1].split('static void ks999_requestViewportForScroll', 1)[0]
        for forbidden in ('%hook UIView', 'updateBackgroundColor', 'dismissTipView',
                          'setIsTransparent:', 'dispatch_async', 'NSTimer',
                          'setHidden:', 'setAlpha:', 'setFrame:'):
            self.assertNotIn(forbidden, group + IMPL)

    def test_binding_is_current_video_card_and_weak(self):
        for token in (
            'host.nextResponder', 'detail.parentViewController', 'root.selectedVC != page',
            'pager.currentIndex', '[candidate superview] != table', '[item viewController] != detail',
            'photo.feedDetailViewController != detail', '[photo viewModel] != model',
            '[model feed] != feed', '!feed.isVideo', 'feed.isPanoramicVideo', '[feed kIsAd]',
            'ks999_speedTipPhotoTip(state.binding.photo) != tip',
        ):
            self.assertIn(token, IMPL)
        self.assertGreaterEqual(IMPL.count('@property (nonatomic, weak)'), 8)
        self.assertIn('[NSMapTable weakToStrongObjectsMapTable]', IMPL)
        self.assertIn('state.hasNativeColor = YES; // nil is a valid native value.', IMPL)

    def test_selected_owner_is_cube_or_the_current_navigation_page(self):
        resolver = IMPL.partition('static UIViewController *ks999_speedTipOwner(')[2].partition('// Resolve only')[0]
        self.assertIn('if (root)', resolver)
        self.assertIn('if (root.selectedVC != page) return nil;', resolver)
        self.assertLess(resolver.index('return root;'), resolver.index('page.navigationController'))
        for token in ('page.parentViewController == nav', 'nav.topViewController == page',
                      'nav.visibleViewController == page', 'nav.presentedViewController',
                      'page.presentedViewController', 'KS999SpeedTipNavigationSelected('):
            self.assertIn(token, resolver)
        for token in ('ks999_speedTipOwner(page)', 'owner.viewIfLoaded', 'rootView.window != window',
                      '[pageView isDescendantOfView:rootView]', 'b.owner = owner;', 'a.owner == b.owner'):
            self.assertIn(token, IMPL)
        self.assertNotIn('!root || root.selectedVC != page', IMPL)

    def test_toggle_restores_only_owned_clear_and_refresh_is_idempotent(self):
        self.assertIn('ks999_refreshSpeedTipBackgrounds();', BAR)
        self.assertIn('KS999SpeedTipMayRestore(state.ownsClear, currentClear, state.hasNativeColor, samePhysical)', IMPL)
        self.assertIn('if (state.ownsClear && !currentClear)', IMPL)
        self.assertIn('continue; // Refresh never reacquires or reapplies a foreign color.', IMPL)
        self.assertIn('state.restoring = YES;', IMPL)
        self.assertIn('state.applying = YES;', IMPL)
        self.assertIn('state.pendingRedirect = YES;', IMPL)
        self.assertIn('state.nativeColor = requested;', IMPL)

    def test_object_argument_and_exception_settlement_match_native_abi(self):
        show = HOOK.split('- (void)showTipViewIn:', 1)[1].split('- (void)didMoveToWindow', 1)[0]
        self.assertIn('onlyTextTip:(id)onlyTextTip', show)
        self.assertIn('%orig(host, onlyTextTip, playBackRate,', show)
        self.assertIn('nativeCompleted = YES;', show)
        self.assertIn('began, nativeCompleted)', show)
        setter = HOOK.split('- (void)setBackgroundColor:', 1)[1].split('- (void)showTipViewIn:', 1)[0]
        self.assertEqual(setter.count('%orig('), 1)
        self.assertIn('@finally', setter)
        self.assertIn('ks999_speedTipDidRedirectNativeBackground(self)', setter)

    def test_scene_mapping_accepts_recorded_clean_speed_only(self):
        scene = IMPL.split('static BOOL ks999_speedTipSceneEligible(', 1)[1].split('// Resolve only', 1)[0]
        for token in ('method_getTypeEncoding', '"B16@0:8"', 'kmpIsBeginLongPressSpeed',
                      'facts.cleanScreen = detail.isInZoomInCleanScreenMode;',
                      'facts.commentZoom = [(KS999KwaiFollowDetail *)detail isInCommentVideoZoomingMode];',
                      'KS999SpeedTipSceneEligible(facts)'):
            self.assertIn(token, scene)
        self.assertIn('KS999SpeedTipMayBeginShow(', IMPL)
        self.assertIn('state.yielded = YES;', IMPL)
        self.assertIn('ks999_speedTipSameBinding(state.binding, current)', IMPL.split('static BOOL ks999_speedTipSamePhysicalOwner(', 1)[1].split('static void ks999_speedTipForget(', 1)[0])

    def test_host_runs_production_predicates(self):
        compiler = 'clang'
        with tempfile.TemporaryDirectory(prefix='ks999-speed-tip-') as temp:
            binary = Path(temp) / 'speed-tip-policy'
            subprocess.run([
                compiler, '-std=c11', '-Wall', '-Wextra', '-Werror',
                '-I', str(P / 'Headers'), str(P / 'Tests/speed-tip-policy.c'),
                '-o', str(binary),
            ], check=True)
            subprocess.run([str(binary)], check=True)


if __name__ == '__main__':
    unittest.main(verbosity=2)
