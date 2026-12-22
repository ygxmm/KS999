#!/usr/bin/env python3
"""分享菜单与下载链静态契约；手势及画质决策另以生产 C 头执行。"""
import unittest
from pathlib import Path
P=Path(__file__).resolve().parents[1]
menu=(P/'Sources/KS999ShareSave.m').read_text()
plan=(P/'Sources/KS999MediaPlan.m').read_text()
writer=(P/'Sources/KS999AlbumWriter.m').read_text()

class Save(unittest.TestCase):
    def test_receivers(self):
        self.assertEqual((P/'Hooks/KS999Main.xm').read_text().count('ks999_installShareSaveHooks();'),1)
        for name in ('KSTabbarShareItemProvider','currentElementForProvider:', 'KSSlideShareItemElement',
                     'itemView', 'KSTabBarNewSlideFeedToolItemView', 'componentDidAppear:reason:',
                     'KSNewImageFeedBottomOperateView','itemLongPressed:', 'longPressGestureRecognizer'):
            self.assertIn('"'+name+'"',menu)
        self.assertEqual(menu.count('MSHookMessageEx('),5)
        self.assertIn('KSSlideShareItemLongPressPanel',menu)
        self.assertIn('KSShareItemLongPressItemModel',menu)
        self.assertIn('showPanelInWindowWith:andItemModels:',menu)
        self.assertIn('handleDidClickItemAt:',menu)
        self.assertIn('receciveLongPressGesture:',menu)
        self.assertIn('nativePress(tool,cmd,sender);',menu)
        self.assertIn('nativeShow(owner,cmd,target,choice ? choice.models : original)',menu)
        self.assertIn('if (!choice) { nativeCommit(owner,cmd,index); return; }', menu)
        self.assertEqual(menu.count('nativeCommit(owner,cmd,index)'), 1)
        self.assertIn('models[(NSUInteger)index] == choice.models[(NSUInteger)index]',menu)
        self.assertIn('choice.fired = YES',menu)
        self.assertNotIn('setActionUrl:',menu)
        self.assertNotIn('setUserId:',menu)
        self.assertNotIn('"didClicked"',menu)
        self.assertNotIn('nextResponder',menu)
        self.assertNotIn('.subviews',menu)
        self.assertIn('ks999_shareRoute(',menu)
        self.assertIn('removeGestureRecognizer:gr',menu)
        self.assertIn('if (gesture.state == UIGestureRecognizerStateBegan',menu)
    def test_menu_and_stale_feed(self):
        self.assertNotIn('UIAlertController',menu)
        self.assertIn('itemViews',menu)
        self.assertIn('itemModels',menu)
        self.assertIn('shareItemProviderProcessor',menu)
        self.assertIn('owners.count != 1',menu)
        self.assertIn('arrow.down.circle.fill',menu)
        self.assertIn('xmark.circle.fill',menu)
        self.assertIn('hidePanelWith:NO',menu)
        self.assertIn('保存全部',menu)
        self.assertIn('保存第%lld张',menu)
        self.assertIn('[@"https" stringByAppendingString:[raw substringFromIndex:4]]',plan)
        self.assertIn('isEqualToString:@"https"',plan)
        self.assertIn('currentPage',menu)
        self.assertIn('numberOfPages',menu)
        self.assertIn('boundFeed(link, NULL) != feed',menu)
        self.assertIn('identity isEqual:readObject(feed,"photoId")',menu)
        self.assertEqual(menu.count('startWithSources:'),1)
        self.assertIn('[NSIndexSet indexSetWithIndex:0]',menu)
        self.assertIn('if (!job || activeWriter != job)',menu)
        self.assertIn('[activeWriter cancel]',menu)
    def test_sources(self):
        for key in ('ks_imageURLs','get4KSingleImageUrl','originUrls','representations',
                    'main_mv_urls','main_mv_url','main_mv_urls_h265','livePhotoStream',
                    'atlasLivePhotoInfos', 'backupUrl','hidden','m3u8Slice','ks999_compareQuality'):
            self.assertIn(key,plan)
        for token in ('ks_thumbnailURLs','thumbnailList','valueForKey:', 'snapshotViewAfterScreenUpdates',
                      'paidTubeVideoStream','AVAssetExportSession','UIImageJPEGRepresentation','UIImagePNGRepresentation'):
            self.assertNotIn(token,plan+menu+writer)
        self.assertIn('if (images.count || collection || hasLive)',plan)
        self.assertIn('liveInfos.count == count',plan)
        self.assertIn('[items addObject:@[]]',plan)
    def test_permission(self):
        self.assertNotIn('canDownloadVideoWithFeed:',menu)
        self.assertIn('photoDownloadDeny',menu)
        for flag in ['kIsPrivate','privacy','isKSerialPayFeed','kste_isPayTube','isAdPayEpisode']:
            self.assertIn('"'+flag+'"',menu)
        self.assertIn('if (best.count) return best.array;',plan)
        self.assertIn('useVipRep',plan)
        self.assertNotIn('downloadUrls',plan)
        self.assertIn('maxBitrate',plan)
        self.assertIn('avgBitrate',plan)
        self.assertIn('if (ks999_compareQuality(qualityOf(rep), best) != 0) break;',plan)
        self.assertIn('allowed ? [KS999MediaPlan planForFeed:feed] : nil',menu)
        self.assertIn('!canSave(feed)',menu)
        self.assertIn('PHAccessLevelAddOnly',writer)
        self.assertNotIn('PHAccessLevelReadWrite',writer)
        self.assertNotIn('requestAuthorization',menu+plan)
        self.assertNotIn('setPhotoDownloadDeny:',menu+plan+writer)
        self.assertIn('Photos AVFoundation ImageIO UniformTypeIdentifiers',(P/'Makefile').read_text())

if __name__=='__main__': unittest.main()
