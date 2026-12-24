#!/usr/bin/env python3
"""实况照片：分流、资源配对、照片事务的静态契约。不能代替真机相册验收。"""
from pathlib import Path
import unittest

root=Path(__file__).resolve().parents[1]
plan,menu,writer,pair=[(root/'Sources'/('KS999'+unit+'.m')).read_text() for unit in ('MediaPlan','ShareSave','AlbumWriter','LivePair')]

class LivePhoto(unittest.TestCase):
    def test_never_treat_live_as_video(self):
        loop=plan.split('if (images.count || collection || hasLive) {',1)[1].split('} else if (video) {',1)[0]
        self.assertIn('liveInfos.count == count ? liveInfos[i] : nil',loop)
        self.assertNotIn('KS999MediaVideo',loop)
        self.assertIn('motion:eligible ? clips.array : @[]',loop)
        self.assertIn('if (eligible && !clips.count && single)',loop)
        self.assertIn('实况照片',loop)
        self.assertNotIn('startWithSources:',writer+menu)
        self.assertIn('plan.items[i].kind != press.kinds[i].unsignedIntegerValue',menu)
        self.assertIn('items = @[items[(NSUInteger)selection]]',menu)

    def test_exactly_one_transaction(self):
        self.assertEqual((writer+pair).count('performChanges:'),1)
        self.assertEqual(writer.count('creationRequestForAsset]'),1)
        self.assertEqual(writer.count('self.saved += 1'),1)
        self.assertLess(writer.index('live != (movie != nil)'),writer.index('performChanges:'))
        tx=writer.split('performChanges:^{',1)[1].split('} completionHandler:',1)[0]
        self.assertEqual(tx.count('addResourceWithType:'),2)
        self.assertIn('if (movie) [asset addResourceWithType:PHAssetResourceTypePairedVideo fileURL:movie',tx)
        self.assertIn('BOOL isVideo = entry.kind == KS999MediaVideo;',writer)
        self.assertIn('PHAssetResourceTypePhoto), @(PHAssetResourceTypePairedVideo)',writer)
        self.assertNotIn('removeItem',tx)

    def test_phases_and_retry(self):
        for text in ('self.coverURL ? entry.motionURLs : entry.urls', 'job.coverURL = file;',
                     'job.currentCandidateIndex = 0;', '[job pairClip:file];', 'self.coverURL = nil;',
                     'live ? entry.motionURLs.count : entry.urls.count', 'if (!photo || !movie || failure)',
                     '[self save:photo uti:nil pairedVideo:movie]'):
            self.assertIn(text,writer)
        self.assertNotIn('PHAssetResourceTypeVideo',writer.split('- (void)pairClip:',1)[1].split('static NSString *photoSaveFailure',1)[0])

    def test_same_identifier(self):
        self.assertEqual(pair.count('NSUUID.UUID.UUIDString'),1)
        for text in ('kCGImagePropertyMakerAppleDictionary', '@"17": identifier','check[maker][@"17"]',
                     'makeCover(cover, self->_photo, self->_identifier)', 'AVMetadataQuickTimeMetadataKeyContentIdentifier, kCMMetadataBaseDataType_UTF8, _identifier',
                     'tag.stringValue isEqualToString:_identifier','kCGImagePropertyPixelWidth','kCGImagePropertyPixelHeight'):
            self.assertIn(text,pair)

    def test_passthrough_and_timed_track(self):
        for text in ('AVFileTypeQuickTimeMovie','AVMediaTypeAudio','AVMediaTypeVideo','asset.hasProtectedContent',
                     'outputSettings:nil sourceFormatHint:hint', 'assetReaderTrackOutputWithTrack:track outputSettings:nil',
                     'track.preferredTransform','appendSampleBuffer:', 'com.apple.quicktime.still-image-time',
                     'kCMMetadataBaseDataType_SInt8', 'AVTimedMetadataGroup', 'appendTimedMetadataGroup:',
                     'AVAssetReaderStatusCompleted', 'AVAssetWriterStatusCompleted'):
            self.assertIn(text,pair)
        self.assertNotIn('AVAssetExportSession',pair)
        self.assertIn(' CoreMedia',(root/'Makefile').read_text())

    def test_full_system_preview_before_acceptance(self):
        for text in ('requestLivePhotoWithResourceFileURLs:@[_photo, _movie]', 'PHLivePhotoInfoIsDegradedKey',
                     'PHLivePhotoInfoCancelledKey','PHLivePhotoInfoErrorKey','result != nil && !failed',
                     'cancelLivePhotoRequestWithRequestID:', 'if (!_completion) return;', '_completion = nil;',
                     'if (!job || !job->_completion) return;', 'dispatch_after(self->_deadline'):
            self.assertIn(text,pair)
        self.assertNotIn('PHPhotoLibrary',pair)
        self.assertNotIn('dispatch_sync(',pair)
        self.assertNotIn('sharedInstance',pair)

if __name__=='__main__': unittest.main()
