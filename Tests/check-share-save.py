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
        self.assertEqual(menu.count('MSHookMessageEx('),4)
        self.assertIn('componentDidDisappear:reason:',menu)
        for legacy in ('KSSlideShareItemLongPressPanel','KSShareItemLongPressItemModel',
                       'showPanelInWindowWith:andItemModels:', 'handleDidClickItemAt:',
                       'receciveLongPressGesture:', 'statusLabel', 'pressSource'):
            self.assertNotIn(legacy,menu)
        self.assertEqual(menu.count('nativePress(tool,cmd,sender);'), 1)
        self.assertIn('handlePress(sender,nil)',menu)
        self.assertIn('handlePress(gesture,self)',menu)
        self.assertIn('objc_getAssociatedObject(gesture,&pressKey)',menu)
        self.assertIn('objc_setAssociatedObject(gesture,&pressKey,press',menu)
        self.assertIn('closePress(currentPress,NO)', menu)
        self.assertIn('UIApplicationWillResignActiveNotification',menu)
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
        self.assertIn('KS999GlassMenu showAtButton:link.button',menu)
        self.assertIn('KS999GlassHUD showAtButton:anchor',menu)
        self.assertIn('shareItemProviderProcessor',menu)
        self.assertIn('owners.count != 1',menu)
        self.assertIn('arrow.down.to.line',menu)
        self.assertIn('xmark',menu)
        self.assertIn('保存全部',menu)
        self.assertIn('保存第 %lld 张',menu)
        self.assertIn('[press.menu trackPoint:[gesture locationInView:window]]',menu)
        self.assertIn('UIGestureRecognizerStateEnded',menu)
        self.assertIn('progressHUD updateDone:done total:total',menu)
        self.assertIn('activeWriter != job',menu)
        self.assertIn('total && saved == total',menu)
        self.assertIn('[@"https" stringByAppendingString:[raw substringFromIndex:4]]',plan)
        self.assertIn('isEqualToString:@"https"',plan)
        self.assertIn('currentPage',menu)
        self.assertIn('numberOfPages',menu)
        self.assertIn('id feed = boundFeed(link,&vc);',menu)
        self.assertIn('feed != press.feed',menu)
        self.assertIn('vc != press.controller',menu)
        self.assertIn('press.identity isEqual:readObject(feed,"photoId")',menu)
        self.assertIn('pageIndex(vc,press.count) != press.page',menu)
        self.assertIn('press.page != selected',menu)
        self.assertIn('ownsHUD(progressHUD)',menu)
        self.assertIn('if (hudLink.source == provider) retireHUD();',menu)
        self.assertEqual(menu.count('startWithItems:'),1)
        self.assertIn('items = @[items[(NSUInteger)selection]];',menu)
        self.assertNotIn('plan.videos',menu)
        self.assertIn('plan.items[(NSUInteger)index].available',menu)
        self.assertIn('press.kinds',menu)
        self.assertIn('if (!job || activeWriter != job)',menu)
        self.assertIn('[activeWriter cancel]',menu)
    def test_sources(self):
        for key in ('ks_imageURLs','get4KSingleImageUrl','originUrls','representations',
                    'ks_playableAVResourceURLs','ks_playableAVResourceURL','photoDownloadResponse','downloadUrls','cdnList',
                    'frameRate','codecs','qualityType',
                    'main_mv_urls','main_mv_url','main_mv_urls_h265','livePhotoStream',
                    'atlasLivePhotoInfos', 'backupUrl','hidden','m3u8Slice','ks999_compareQuality'):
            self.assertIn(key,plan)
        for token in ('ks_thumbnailURLs','thumbnailList','valueForKey:', 'snapshotViewAfterScreenUpdates',
                      'paidTubeVideoStream','AVAssetExportSession','UIImageJPEGRepresentation'):
            self.assertNotIn(token,plan+menu+writer)
        # 原图、菜单和视频都不能重编码；唯一例外是按内容核验的 KVIF 静图。
        self.assertNotIn('UIImagePNGRepresentation',plan+menu)
        self.assertEqual(writer.count('UIImagePNGRepresentation('),1)
        fallback = writer.split('static NSURL *decodeKVIFToPNG(',1)[1].split('static NSString *movieType(',1)[0]
        self.assertLess(fallback.index('!ks999_kvifStillSize('), fallback.index('UIImagePNGRepresentation('))
        self.assertIn('if (!video && !uti) return decodeKVIFToPNG(',writer)
        self.assertEqual(writer.count('decodeKVIFToPNG('),2)
        self.assertIn('if (images.count || collection || hasLive)',plan)
        self.assertIn('liveInfos.count == count',plan)
        self.assertIn('initWithKind:KS999MediaLivePhoto urls:@[] motion:@[]',plan)
        self.assertIn('initWithKind:KS999MediaLivePhoto urls:covers',plan)
        self.assertIn('NSArray *covers = stillFiles(feed, raw, NO, i, count);',plan)
        self.assertIn('NSArray *urls = stillFiles(feed, raw, count == 1, i, count);',plan)
        self.assertIn('feedOriginals.count == pages',plan)
        self.assertIn('self.kind != KS999MediaLivePhoto || self.motionURLs.count',plan)
        self.assertNotIn('实况片段',plan)
    def test_permission(self):
        # 不再读快手的下载许可：付费、受保护、服务端拒绝标记都不参与可保存判定。
        self.assertNotIn('canDownloadVideoWithFeed:',menu)
        for token in ('photoDownloadDeny','photoDownloadResponse','isKSerialPayFeed',
                      'isKsTube_PaySerialFeed','kste_isPayTube','kste_isTubePayFeed','isAdPayEpisode'):
            self.assertNotIn(token,menu)
        self.assertNotIn('该作品不允许保存',menu)
        self.assertNotIn('canSave(',menu)
        # 菜单构建与松手提交各取一次计划，除此之外没有第二道许可闸门。
        self.assertEqual(menu.count('[KS999MediaPlan planForFeed:feed]'),2)
        for marker in ('"privacy"', '"kIsPrivate"'):
            self.assertNotIn(marker,menu)
        self.assertIn('if (!best.count) appendOfficialDownload(best, feed, NO);',plan)
        self.assertNotIn('useVipRep',plan)
        self.assertIn('field(response,@"downloadUrls")',plan)
        self.assertIn('maxBitrate',plan)
        self.assertIn('avgBitrate',plan)
        self.assertIn('ks999_compareQuality(rank,best)',plan)
        self.assertIn('if (!files.count) continue;',plan)
        self.assertIn('if (order > 0) continue;',plan)
        self.assertIn('if (urls.count) return urls.array;',plan)
        self.assertIn('if (!appendStream(urls,field(meta,@"videoStream"),knownSize)) return @[];',plan)
        self.assertIn('PHAccessLevelAddOnly',writer)
        self.assertNotIn('PHAccessLevelReadWrite',writer)
        self.assertNotIn('requestAuthorization',menu+plan)
        self.assertNotIn('setPhotoDownloadDeny:',menu+plan+writer)
        self.assertIn('Photos AVFoundation ImageIO UniformTypeIdentifiers',(P/'Makefile').read_text())

if __name__=='__main__': unittest.main()
