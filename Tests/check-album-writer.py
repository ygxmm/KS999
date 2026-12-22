#!/usr/bin/env python3
"""Static contract checks for KS999AlbumWriter; no iOS SDK/runtime required."""
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1]
header = (root / "Sources/KS999AlbumWriter.h").read_text(encoding="utf-8")
source = (root / "Sources/KS999AlbumWriter.m").read_text(encoding="utf-8")

checks = {
    "public start signature": re.search(
        r"startWithSources:\s*\(NSArray<NSArray<NSURL\s*\*>\s*\*>\s*\*\)sources\s+"
        r"videos:\s*\(NSIndexSet\s*\*\)videos", header),
    "public cancellation API": "- (void)cancel;" in header,
    "add-only authorization only": "PHAccessLevelAddOnly" in source and "PHAccessLevelReadWrite" not in source,
    "missing usage description guarded": "NSPhotoLibraryAddUsageDescription" in source,
    "ephemeral download session": "ephemeralSessionConfiguration" in source and "downloadTaskWithRequest:" in source,
    "no cookie or credential store": all(token in source for token in (
        "HTTPShouldSetCookies = NO", "HTTPCookieStorage = nil", "URLCredentialStorage = nil")),
    "HTTPS and redirect restrictions": all(s in source for s in ('isSafeHTTPSURL(url)', 'willPerformHTTPRedirection:', 'isSafeHTTPSURL(request.URL) ? request : nil', '!url.user.length && !url.password.length')),
    "cancel before commit, cleanup after transaction": 'if (job.cancelled)' in source and 'if (!self.saving && !self.task)' in source and source.index('performChanges:') < source.index('removeItemAtURL:fileURL'),
    "video has complete file container": '"ftyp"' in source and 'hasProtectedContent' in source and 'CGImageSourceGetStatus(src) == kCGImageStatusComplete' in source,
    "video lets PhotoKit infer its UTI": "*outType = video ? nil : uti;" in source,
    "PhotoKit save errors are classified": "PHPhotosErrorDomain" in source and "case 3302" in source and "case 3305" in source and "case 3311" in source,
    "only 3302 retries remaining same-tier candidates": "ks999_shouldRetryInvalidPhotoResource(self.cancelled, photoError, error.code" in source and "candidateCount" in source,
    "HTTP response validation": "httpResponse.statusCode == 200" in source and "isSafeHTTPSURL(httpResponse.URL)" in source,
    "ImageIO validates raw image bytes": "CGImageSourceCreateWithURL" in source and "UIImage" not in source,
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
