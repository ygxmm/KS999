#!/usr/bin/env python3
"""Static contract checks for KS999AlbumWriter; no iOS SDK/runtime required."""
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1]
header = (root / "Sources/KS999AlbumWriter.h").read_text(encoding="utf-8")
source = (root / "Sources/KS999AlbumWriter.m").read_text(encoding="utf-8")

checks = {
    "public start signature": re.search(r"startWithItems:\s*\(NSArray<KS999MediaItem\s*\*>\s*\*\)items", header),
    "public cancellation API": "- (void)cancel;" in header,
    "add-only authorization only": "PHAccessLevelAddOnly" in source and "PHAccessLevelReadWrite" not in source,
    "missing usage description guarded": "NSPhotoLibraryAddUsageDescription" in source,
    "ephemeral download session": "ephemeralSessionConfiguration" in source and "downloadTaskWithRequest:" in source,
    "no cookie or credential store": all(token in source for token in (
        "HTTPShouldSetCookies = NO", "HTTPCookieStorage = nil", "URLCredentialStorage = nil")),
    "HTTPS and redirect restrictions": all(s in source for s in ('isSafeHTTPSURL(url)', 'willPerformHTTPRedirection:', 'isSafeHTTPSURL(request.URL) ? request : nil', '!url.user.length && !url.password.length')),
    "cancel and cleanup barriers": all(s in source for s in (
        'if (job.cancelled)', '[self.pairing cancel]', 'if (self.finished || self.task || self.pairing || self.saving) return;',
        'if (!owner || self.pairing != owner || self.finished) return;')) and
        source.index('performChanges:') < source.index('completionHandler:^(BOOL success, NSError *error)') < source.rindex('removeItemAtURL:fileURL'),
    "video has complete file container": '"ftyp"' in source and 'hasProtectedContent' in source and 'CGImageSourceGetStatus(src) == kCGImageStatusComplete' in source,
    "video lets PhotoKit infer its UTI": "*outType = video ? nil : uti;" in source,
    "unclassified PhotoKit error includes code": "相册写入失败（%@ 错误码 %ld）" in source and "domainName" in source,
    "PhotoKit save errors are classified": "PHPhotosErrorDomain" in source and "case 3302" in source and "case 3305" in source and "case 3311" in source,
    "only 3302 retries remaining same-tier candidates": "ks999_shouldRetryInvalidPhotoResource(self.cancelled, photoError, error.code" in source and "candidateCount" in source,
    "HTTP response validation": "httpResponse.statusCode == 200" in source and "isSafeHTTPSURL(httpResponse.URL)" in source,
    "ImageIO retains raw images and checks zero-frame input": all(token in source for token in (
        'CGImageSourceCreateWithURL', 'CGImageSourceGetType(src)', '[imageType conformsToType:UTTypeImage]',
        'if (!expectedWidth && frameCount) type = identifier;', 'kCGImageSourceShouldCacheImmediately',
        'CGImageSourceCreateImageAtIndex(src, 0,', 'CGImageRelease(frame)')),
    "normal media remain untouched": all(s in source for s in (
        'video ? movieType(temp) : imageType(temp, 0, 0)', 'if (!video && !uti) return decodeKVIFToPNG(',
        'moveItemAtURL:temp toURL:file')) and source.count('UIImagePNGRepresentation(') == 1,
    "host decoder instance has verified ABI": all(s in source for s in (
        'NSClassFromString(@"SDWebImageHeifCoder")', '"B24@0:8@16"', '"@32@0:8@16@24"',
        '[[cls alloc] init]', '![coder canDecodeFromData:data]', 'decodedImageWithData:data options:'))
        and 'sharedCoder' not in source and 'dispatch_sync(' not in source,
    "reject animated, rotated or reduced output": all(s in source for s in (
        'animatedImageFrameCount', 'image.images.count', 'image.imageOrientation != UIImageOrientationUp',
        'CGImageGetWidth(pixels) != width', 'CGImageGetHeight(pixels) != height')),
    "PNG verified after writing or removed": all(s in source for s in (
        'frameCount == 1', 'isEqualToString:@"public.png"', 'CGImageGetWidth(frame) == expectedWidth',
        'CGImageGetHeight(frame) == expectedHeight', 'if (candidate && !accepted)',
        'removeItemAtURL:candidate', '*outType = verified;'))
        and source.index('writeToURL:candidate') < source.index('imageType(candidate, width, height)')
        < source.index('accepted = YES;') and 'removeItemAtURL:source' not in source,
    "bounded, static single-item fallback": source.index('KS999_KVIF_MAX_BYTES') < source.index('dataWithContentsOfURL:source')
        < source.index('ks999_kvifStillSize(') < source.index('[coder canDecodeFromData:data]')
        < source.index('UIImagePNGRepresentation(image)'),
    "AVFoundation validates video track": "tracksWithMediaType:AVMediaTypeVideo" in source,
    "PhotoKit saves original file URL": "addResourceWithType:resourceType fileURL:fileURL options:options" in source,
    "videos use video resource": "isVideo ? PHAssetResourceTypeVideo : PHAssetResourceTypePhoto" in source,
    "unique task temp directory": "KS999AlbumWriter-%@" in source and "removeItemAtURL:self.temporaryDirectoryURL" in source,
    "bounded requests": "timeoutIntervalForRequest = 45.0" in source and "timeoutIntervalForResource = 300.0" in source,
    "candidate retry": "recordCandidateFailureForURL:" in source and "self.currentCandidateIndex += 1" in source,
    "callbacks routed to main": "dispatch_get_main_queue()" in source,
    "single-use writer": "if (self.started)" in source,
}
failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(("PASS" if ok else "FAIL") + ": " + name)
if failed:
    print(f"{len(failed)} of {len(checks)} checks failed", file=sys.stderr)
    sys.exit(1)
print(f"All {len(checks)} static contract checks passed.")
