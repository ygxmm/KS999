"""冷启动提交顺序与颜色状态的源码合同；不替代 UIKit 真机验收。"""
from pathlib import Path
import re
import sys
import unittest
P = Path(sys.argv.pop(1)) if len(sys.argv) > 1 and not sys.argv[1].startswith('-') else Path(__file__).resolve().parents[1]
V = (P/'Sources/KS999Viewports.m').read_text()
H = (P/'Hooks/KS999ViewportHooks.xm').read_text()
B = (P/'Sources/KS999BottomBar.m').read_text()
C = (P/'Sources/KS999BarContrast.m').read_text() if (P/'Sources/KS999BarContrast.m').exists() else ''

class Contracts(unittest.TestCase):
    def test_first_layout_replaces_deferred_only_path(self):
        now = V.partition('void ks999_finishFeaturedViewportLayout(')[2].partition('void ks999_requestViewportUpdate(')[0]
        for s in ('if (state.updating) return;', 'ks999_updateViewport(bar, state);',
                  'KSGRTabBarFeaturedBrowseViewController', 'setDisableActions:YES'):
            self.assertIn(s, now)
        self.assertNotIn('dispatch_async', now)
        body = V.partition('void ks999_requestFeaturedMediaUpdate(')[2].partition('static void ks999_reconcileFeaturedMedia(')[0]
        self.assertIn('ks999_finishFeaturedViewportLayout(detail);', body)
        self.assertNotIn('ks999_requestViewportUpdate', body)
        self.assertEqual(V.count('[photo resetComponentFrame];'), 1)

    def test_native_pages_player_uses_same_media_writer(self):
        body = V.partition('static void ks999_reconcileFeaturedMedia(')[2].partition('static void ks999_restoreFeed(')[0]
        self.assertIn('ks999_featuredPlayerBelongsToMedia(', body)
        self.assertNotIn('player.superview != media ||', body)
        self.assertIn('player.superview != media && [photo respondsToSelector:@selector(photoPagesView)] ? photo.photoPagesView : nil', body)
        self.assertIn('object_getClass(pages) == objc_getClass("KSThanosPagesView")', body)
        self.assertIn('exactPages && [player isDescendantOfView:pages]', body)
        for value in ('media.window', 'player.window', 'pages.superview', 'pages.window'):
            self.assertIn(value, body)
        self.assertLess(body.index('ks999_featuredPlayerBelongsToMedia('), body.index('[photo resetComponentFrame];'))
        self.assertEqual(body.count('[photo resetComponentFrame];'), 1)
        for bad in ('setFrame:', '.frame =', '.bounds =', 'dispatch_after', 'dispatch_async', 'layoutIfNeeded'):
            self.assertNotIn(bad, body)

    def test_native_pages_keeps_current_feed_restore_and_dedup(self):
        body = V.partition('static void ks999_reconcileFeaturedMedia(')[2].partition('static void ks999_restoreFeed(')[0]
        for gate in ('record.owner != owner', 'record.config != config', 'record.table != table',
                     'record.bar != bar', 'record.restoredConfig', 'ks999_isBottomBarTransparentEnabled()',
                     'candidate.index != index', 'if (cell) return;', 'item.layoutConfig != config',
                     'detail.updatingContentLayout', 'ks999_videoZooming(detail)',
                     'photo.feedDetailViewController != detail', '!model.isVideo', 'model.isPanoramicVideo',
                     '!layout.isFullScreenAdapted', 'media.superview != host',
                     '[photo useDuoContentLayout]', '[photo useAdPhotoLayout]', '[photo useProfileStateLayout]',
                     'ks999_mediaViewportNeedsReset(', 'ks999_failedFeaturedMediaLayoutKey'):
            self.assertIn(gate, body)
        self.assertIn('#import "KS999FollowDetail.h"', V)
        declaration = (P/'Headers/KS999FollowDetail.h').read_text()
        self.assertIn('@property (nonatomic, readonly) UIView *photoPagesView;', declaration)

    def test_layout_hooks_use_same_commit(self):
        for name in ('KS999KwaiCubeRootAppearance', 'KS999KwaiVideoBrowse'):
            hook = H.partition('%hook '+name)[2].partition('%end')[0]
            self.assertIn('ks999_finishFeaturedViewportLayout(self);', hook)
        self.assertEqual(H.count('%init(KS999ViewportFeaturedMedia,'), 1)

    def test_four_native_titles_only(self):
        for s in ('object_getClass(item) != itemClass', '@selector(titleLabel)', '@selector(tabSkinLabel)',
                  'root.boxBarView != bar', '[label isDescendantOfView:item]',
                  '[labels isEqualToArray:ks999_nativeTitles(bar, after)]', 'owners[i] != after[i]',
                  'record.item != owners[i]', 'record.item.isSelected', 'record.appliedSelected == selected'):
            self.assertIn(s, C)
        self.assertNotIn('%hook UILabel', H)

    def test_sample_does_not_include_bar_or_persist_pixels(self):
        for s in ('[bar isDescendantOfView:canvas]', 'width = 128, height = 12',
                  'afterScreenUpdates:NO', 'unsigned char pixels[width * height * 4]', '@autoreleasepool'):
            self.assertIn(s, C)
        for bad in ('writeToFile:', 'UIImagePNGRepresentation', 'UIImageJPEGRepresentation', 'UIGraphicsBeginImageContextWithOptions(canvas.bounds.size'):
            self.assertNotIn(bad, C)

    def test_foreground_and_bounded_sampling(self):
        for s in ('applicationState != UIApplicationStateActive', 'now >= state.nextSample',
                  'duration > .028 ? 2.0 : .65', '700 * NSEC_PER_MSEC', 'dispatch_source_cancel',
                  '__weak KS999KwaiCubeBottomBar *weakBar', 'if (state.sampling) return;',
                  'if (state.canvas != canvas)', 'if (!selectedRoot) return nil;'):
            self.assertIn(s, C)

    def test_sampling_and_page_identity(self):
        self.assertEqual(C.count('drawViewHierarchyInRect:'), 1)
        self.assertIn('ks999_titleBackdrop(', C)
        for term in ('UIGraphicsPushContext(bitmap)', 'UIGraphicsPopContext()', 'x1 - x0, y1 - y0',
                     'ks999_pagerMoving(pager)', 'state.pageIndex', 'pager.currentIndex',
                     'index != state.pageIndex', 'ks999_resetTitleState(state)', 'ks999_nativeRuns(',
                     'ks999_contrastPager(bar, canvas, &current)', 'pager != current',
                     'pager.layer.presentationLayer', 'pager.isRepositioning', 'pager.isFastAnimation',
                     'current.timer == weakTimer', 'pager.tracking || pager.dragging || pager.decelerating'):
            self.assertIn(term, C)
        self.assertNotIn('CGContextDrawImage(', C)
        self.assertNotIn('UIGraphicsGetImageFromCurrentImageContext', C)
        apply = C.split('static void ks999_applyTitle(', 1)[1].split('static BOOL ks999_sampleBackdrop(', 1)[0]
        self.assertLess(apply.index('if (sampled)'), apply.index('ks999_observeTitle('))
        self.assertLess(apply.index('record.tone = tone;'), apply.index('record.appliedSelected == selected'))
        self.assertLess(apply.index('if (!tone.hasChoice)'), apply.index('label.textColor = color;'))
        self.assertLess(C.index('ks999_pagerMoving(pager)'), C.index('ks999_sampleBackdrop(canvas, labels,'))

    def test_settled_page_refresh_and_invalidation(self):
        refresh = C.split('static void ks999_refreshContrast(',1)[1].split('void ks999_refreshSettledTitles(',1)[0]
        self.assertLess(refresh.index('ks999_pagerMoving(pager)'), refresh.index('index != state.pageIndex'))
        self.assertLess(refresh.index('index != state.pageIndex'), refresh.index('now >= state.nextSample'))
        self.assertIn('index != state.pageIndex)) ks999_resetTitleState(state);', refresh)
        reset = C.split('static void ks999_resetTitleState(',1)[1].split('static void ks999_stopContrast(',1)[0]
        for token in ('ks999_restoreTitles(state)', '[state.labels removeAllObjects]', 'state.nextSample = 0'):
            self.assertIn(token, reset)
        self.assertIn('if (!state.timer || state.sampling) return;', C)
        self.assertIn('pager.currentIndex == state.pageIndex', C)
        self.assertEqual(C.count('dispatch_source_create('), 1)
        self.assertIn('ks999_updateViewport(weakBar, state);\n        ks999_refreshSettledTitles(weakBar);', V)
        self.assertNotIn('CADisplayLink', C)

    def test_native_color_adoption_and_restore(self):
        for s in ('ks999_equal(label.attributedText, record.appliedAttributed)',
                  'ks999_equal(label.textColor, record.appliedColor)', 'record.nativeAttributed',
                  'label.text = record.nativeText;', 'NSStrokeColorAttributeName', 'NSStrokeWidthAttributeName',
                  '[state.labels removeObjectForKey:old]'):
            self.assertIn(s, C)
        main = (P/'Hooks/KS999Main.xm').read_text()
        self.assertEqual(main.count('ks999_prepareBottomBarContrast(self);'), 2)
        self.assertNotIn('ks999_prepareBottomBarContrast(bar);', B)
        plain_layout = main.partition('%hook KS999KwaiCubeBottomBar')[2].partition('- (void)updateBarColor')[0]
        self.assertNotIn('ks999_prepareBottomBarContrast', plain_layout)
        self.assertIn('ks999_updateBottomBarContrast(bar, state && owned && ks999_isBottomBarTransparentEnabled());', B)

if __name__ == '__main__': unittest.main(verbosity=2)
