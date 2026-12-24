#import "KS999AlbumWriter.h"
#import "KS999MediaPlan.h"
#import "KS999LivePair.h"
#import "KS999ShareSavePolicy.h"
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <Photos/Photos.h>
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "KS999KVIF.h"
#import <objc/runtime.h>

// 14.11.30 / 10137 已核方法签名。只对单次解码创建实例，不链接宿主类、不改全局配置。
@protocol KS999KVIFDecoding <NSObject>
- (BOOL)canDecodeFromData:(NSData *)data;
- (UIImage *)decodedImageWithData:(NSData *)data options:(NSDictionary *)options;
@end

// 状态在主线程串行推进。同一项的下载、实况配对和相册事务互斥，结束前不删除在用文件。
@interface KS999AlbumWriter () <NSURLSessionTaskDelegate>
@property(nonatomic, copy) NSArray<KS999MediaItem *> *items;
@property(nonatomic, strong) NSURL *coverURL;
@property(nonatomic, strong) KS999LivePair *pairing;
@property(nonatomic, copy) void (^progress)(NSUInteger, NSUInteger);
@property(nonatomic, copy) void (^completion)(NSUInteger, NSUInteger, NSString *);
@property(nonatomic, strong) NSURL *temporaryDirectoryURL;
@property(nonatomic, strong) NSURLSession *session;
@property(nonatomic, strong) NSURLSessionDownloadTask *task;
@property(nonatomic, copy) NSString *lastFailure;
@property(nonatomic) NSUInteger item, currentCandidateIndex, saved;
@property(nonatomic) BOOL started, cancelled, saving, finished;
- (void)next;
- (void)finish;
@end

static BOOL isSafeHTTPSURL(NSURL *url) {
    return [url isKindOfClass:NSURL.class] && [url.scheme.lowercaseString isEqualToString:@"https"] &&
           url.host.length && !url.user.length && !url.password.length;
}

// 不按后缀猜格式。原始图片沿用 ImageIO 路径；转换产生的 PNG 须能完整解出唯一帧且尺寸一致。
static NSString *imageType(NSURL *file, uint32_t expectedWidth, uint32_t expectedHeight) {
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)file, NULL);
    if (!src) return nil;
    NSString *type = nil;
    if (CGImageSourceGetStatus(src) == kCGImageStatusComplete) {
        CFStringRef sourceType = CGImageSourceGetType(src);
        NSString *identifier = sourceType ? [(__bridge NSString *)sourceType copy] : nil;
        UTType *imageType = identifier.length ? [UTType typeWithIdentifier:identifier] : nil;
        if (imageType && [imageType conformsToType:UTTypeImage]) {
            size_t frameCount = CGImageSourceGetCount(src);
            if (!expectedWidth && frameCount) type = identifier;
            else if (!expectedWidth || (frameCount == 1 && [identifier isEqualToString:@"public.png"])) {
                // 16.6 部分 HEIF 为 complete 但没有可解帧，不能仅凭声明类型写入相册。
                NSDictionary *options = @{ (__bridge NSString *)kCGImageSourceShouldCacheImmediately: @YES };
                CGImageRef frame = CGImageSourceCreateImageAtIndex(src, 0, (__bridge CFDictionaryRef)options);
                if (frame) {
                    if (!expectedWidth || (CGImageGetWidth(frame) == expectedWidth &&
                                           CGImageGetHeight(frame) == expectedHeight)) type = identifier;
                    CGImageRelease(frame);
                }
            }
        }
    }
    CFRelease(src);
    return type;
}

static BOOL kvifMethodMatches(Class cls, SEL selector, const char *expected) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    const char *actual = method ? method_getTypeEncoding(method) : NULL;
    return actual && !strcmp(actual, expected);
}

// NSURLSession 的串行回调仍持有下载临时文件。只在原图路径失败后进入；不阻塞主线程。
static NSURL *decodeKVIFToPNG(NSURL *source, NSURL *directory, NSString **outType, NSString **failure) {
    NSNumber *size = nil;
    if (![source getResourceValue:&size forKey:NSURLFileSizeKey error:NULL] ||
        size.unsignedLongLongValue < 16 || size.unsignedLongLongValue > KS999_KVIF_MAX_BYTES) return nil;
    uint32_t width = 0, height = 0;
    NSURL *candidate = nil;
    BOOL accepted = NO;
    @try {
        @autoreleasepool {
            NSData *data = [NSData dataWithContentsOfURL:source options:NSDataReadingMappedIfSafe error:NULL];
            if (data.length != size.unsignedLongLongValue ||
                !ks999_kvifStillSize(data.bytes, data.length, &width, &height)) return nil;
            *failure = @"当前快手版本无法解码这张 KVIF 图片";
            Class cls = NSClassFromString(@"SDWebImageHeifCoder");
            if (!kvifMethodMatches(cls, @selector(canDecodeFromData:), "B24@0:8@16") ||
                !kvifMethodMatches(cls, @selector(decodedImageWithData:options:), "@32@0:8@16@24")) return nil;
            id<KS999KVIFDecoding> coder = [[cls alloc] init];
            if (![coder canDecodeFromData:data]) return nil;
            UIImage *image = [coder decodedImageWithData:data options:@{ @"decodeScaleFactor": @1.0 }];
            // 只接受普通、方向正确、与容器像素一致的静图，不降级为首帧或缩略图。
            if (![image isKindOfClass:UIImage.class] || [image respondsToSelector:NSSelectorFromString(@"animatedImageFrameCount")] ||
                image.images.count || image.duration > 0 || image.imageOrientation != UIImageOrientationUp) return nil;
            CGImageRef pixels = image.CGImage;
            if (!pixels || CGImageGetWidth(pixels) != width || CGImageGetHeight(pixels) != height) return nil;
            *failure = @"图片转为 PNG 失败，请检查剩余空间";
            NSData *png = UIImagePNGRepresentation(image);
            if (!png.length) return nil;
            NSString *name = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"png"];
            candidate = [directory URLByAppendingPathComponent:name isDirectory:NO];
            if (![png writeToURL:candidate options:NSDataWritingAtomic error:NULL]) return nil;
        }
        // 先释放解码器、位图和编码数据，再读回新文件。下载原件由 URLSession 在回调结束后清理。
        *failure = @"转换后的 PNG 校验失败";
        NSString *verified = imageType(candidate, width, height);
        if (!verified) return nil;
        *outType = verified;
        accepted = YES;
        return candidate;
    } @finally {
        if (candidate && !accepted) [NSFileManager.defaultManager removeItemAtURL:candidate error:NULL];
    }
}

static NSString *movieType(NSURL *file) {
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingFromURL:file error:NULL];
    NSData *prefix = [handle readDataUpToLength:12 error:NULL];
    [handle closeAndReturnError:NULL];
    if (prefix.length != 12) return nil;
    const unsigned char *p = prefix.bytes;
    if (memcmp(p + 4, "ftyp", 4) != 0) return nil;
    return !memcmp(p + 8, "qt  ", 4) ? @"com.apple.quicktime-movie" : @"public.mpeg-4";
}
static NSURL *claimFile(NSURL *temp, NSURL *directory, BOOL video, NSString **outType, NSString **failure) {
    if (!temp.isFileURL) return nil;
    NSString *uti = video ? movieType(temp) : imageType(temp, 0, 0);
    if (!video && !uti) return decodeKVIFToPNG(temp, directory, outType, failure);
    NSString *ext = uti.length ? [UTType typeWithIdentifier:uti].preferredFilenameExtension : nil;
    if (!ext.length) return nil;
    NSString *filename = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:ext];
    NSURL *file = [directory URLByAppendingPathComponent:filename isDirectory:NO];
    if (![NSFileManager.defaultManager moveItemAtURL:temp toURL:file error:NULL]) return nil;
    if (video) {
        AVURLAsset *asset = [AVURLAsset URLAssetWithURL:file options:nil];
        if (asset.hasProtectedContent || ![asset tracksWithMediaType:AVMediaTypeVideo].count) {
            [NSFileManager.defaultManager removeItemAtURL:file error:NULL];
            return nil;
        }
    }
    // PhotoKit 在 iOS 16 对部分 HEVC/HDR MP4 会拒绝手工固定 public.mpeg-4（3302）。
    // 视频仍用已识别的 UTI 决定扩展名，但交给 PhotoKit 从资源和文件本身推断类型。
    *outType = video ? nil : uti;
    return file;
}

@implementation KS999AlbumWriter
- (void)startWithItems:(NSArray<KS999MediaItem *> *)items
               progress:(void (^)(NSUInteger, NSUInteger))progress
             completion:(void (^)(NSUInteger, NSUInteger, NSString *))completion {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self startWithItems:items progress:progress completion:completion];
        });
        return;
    }
    if (self.started) { completion(0, items.count, @"已有保存任务"); return; }
    self.started = YES;
    self.items = items;
    self.progress = progress;
    self.completion = completion;
    self.progress(0, self.items.count);
    if (self.finished) return;
    NSString *usage = [NSBundle.mainBundle objectForInfoDictionaryKey:@"NSPhotoLibraryAddUsageDescription"];
    if (!self.items.count || ![usage isKindOfClass:NSString.class] || !usage.length) {
        self.lastFailure = self.items.count ? @"快手缺少相册添加权限说明" : @"没有可保存的资源";
        [self finish];
        return;
    }
    PHAuthorizationStatus status = [PHPhotoLibrary authorizationStatusForAccessLevel:PHAccessLevelAddOnly];
    if (status == PHAuthorizationStatusNotDetermined) {
        [PHPhotoLibrary requestAuthorizationForAccessLevel:PHAccessLevelAddOnly handler:^(PHAuthorizationStatus result) {
            dispatch_async(dispatch_get_main_queue(), ^{ [self authorized:result]; });
        }];
    } else [self authorized:status];
}

- (void)authorized:(PHAuthorizationStatus)status {
    if (self.finished || self.cancelled) return;
    if (status != PHAuthorizationStatusAuthorized && status != PHAuthorizationStatusLimited) {
        self.lastFailure = @"请在系统设置中允许快手添加照片";
        [self finish]; return;
    }
    NSString *folder = [NSString stringWithFormat:@"KS999AlbumWriter-%@", NSUUID.UUID.UUIDString];
    NSURL *dir = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:folder] isDirectory:YES];
    if (![NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:NO attributes:nil error:NULL]) {
        self.lastFailure = @"无法创建临时文件，请检查剩余空间";
        [self finish]; return;
    }
    self.temporaryDirectoryURL = dir;
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.HTTPShouldSetCookies = NO;
    config.HTTPCookieStorage = nil;
    config.URLCredentialStorage = nil;
    config.URLCache = nil;
    config.timeoutIntervalForRequest = 45.0;
    config.timeoutIntervalForResource = 300.0;
    self.session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:nil];
    [self next];
}

- (void)cancel {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ [self cancel]; }); return; }
    if (!self.started || self.finished || self.cancelled) return;
    self.cancelled = YES;
    [self.task cancel];
    [self.pairing cancel];
    // 等待下载/配对结束或已提交事务回执，再回收任务目录。
    [self finish];
}

- (void)advance {
    if (self.coverURL) [NSFileManager.defaultManager removeItemAtURL:self.coverURL error:NULL];
    self.coverURL = nil;
    self.item += 1;
    self.currentCandidateIndex = 0;
    self.progress(self.item, self.items.count);
}

- (void)recordCandidateFailureForURL:(__unused NSURL *)url reason:(NSString *)reason {
    self.lastFailure = reason;
    [self next];
}

- (void)next {
    if (self.finished || self.saving || self.pairing || self.task) return;
    NSURL *url = nil;
    KS999MediaItem *entry = nil;
    while (!self.cancelled && self.item < self.items.count) {
        entry = self.items[self.item];
        NSArray *candidates = self.coverURL ? entry.motionURLs : entry.urls;
        if (!entry.available || self.currentCandidateIndex >= candidates.count) {
            if (!entry.available) self.lastFailure = entry.kind == KS999MediaLivePhoto ?
                @"实况封面或动态片段缺失" : @"部分作品没有可用资源";
            [self advance];
            continue;
        }
        url = candidates[self.currentCandidateIndex];
        self.currentCandidateIndex += 1;
        if (isSafeHTTPSURL(url)) break;
        url = nil;
    }
    if (self.cancelled || self.item == self.items.count || !url) { [self finish]; return; }
    NSURL *dir = self.temporaryDirectoryURL;
    BOOL live = entry.kind == KS999MediaLivePhoto;
    BOOL isVideo = entry.kind == KS999MediaVideo || (live && self.coverURL != nil);
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPShouldHandleCookies = NO;
    __weak typeof(self) weakSelf = self;
    self.task = [self.session downloadTaskWithRequest:request completionHandler:^(NSURL *temp, NSURLResponse *response, NSError *error) {
        NSHTTPURLResponse *httpResponse = [response isKindOfClass:NSHTTPURLResponse.class] ? (id)response : nil;
        NSURL *file = nil;
        NSString *type = nil;
        NSString *conversionFailure = nil;
        if (!error && isSafeHTTPSURL(httpResponse.URL) && httpResponse.statusCode == 200) {
            @try { file = claimFile(temp, dir, isVideo, &type, &conversionFailure); }
            @catch (__unused NSException *exception) { file = nil; }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            KS999AlbumWriter *job = weakSelf;
            if (!job || job.finished) return;
            job.task = nil;
            if (job.cancelled) { [job finish]; return; }
            if (!file) {
                NSString *failure = error ? @"下载失败，请检查网络" : (conversionFailure ?: @"资源已过期或格式不受支持");
                [job recordCandidateFailureForURL:url reason:failure];
                return;
            }
            if (!live) {
                [job save:file uti:type pairedVideo:nil];
            } else if (!isVideo) {
                job.coverURL = file;
                job.currentCandidateIndex = 0;
                [job next];
            } else {
                [job pairClip:file];
            }
        });
    }];
    [self.task resume];
}

- (void)pairClip:(NSURL *)clip {
    KS999LivePair *pair = [KS999LivePair new];
    self.pairing = pair;
    __weak KS999LivePair *owner = pair;
    [pair prepareCover:self.coverURL clip:clip directory:self.temporaryDirectoryURL
           completion:^(NSURL *photo, NSURL *movie, NSString *failure) {
        if (!owner || self.pairing != owner || self.finished) return;
        self.pairing = nil;
        [NSFileManager.defaultManager removeItemAtURL:clip error:NULL];
        if (self.cancelled) { [self finish]; return; }
        if (!photo || !movie || failure) {
            self.lastFailure = failure ?: @"实况照片配对失败";
            [self next];
            return;
        }
        [self save:photo uti:nil pairedVideo:movie];
    }];
}

static NSString *photoSaveFailure(NSError *error) {
    if ([error.domain isEqualToString:PHPhotosErrorDomain]) {
        switch (error.code) {
            case 3302: return @"相册拒绝了这个资源，已跳过";
            case 3303: return @"视频文件在写入相册前已丢失";
            case 3305: return @"相册空间不足";
            case 3310: return @"系统限制了相册写入";
            case 3311: return @"相册添加权限已被拒绝";
            default: break;
        }
    }
    if (!error) return @"相册写入失败，请检查格式、权限和剩余空间";
    NSString *domainName = [error.domain isEqualToString:PHPhotosErrorDomain] ? @"PhotoKit" :
        ([error.domain isEqualToString:NSCocoaErrorDomain] ? @"Foundation" :
         ([error.domain isEqualToString:NSPOSIXErrorDomain] ? @"POSIX" : @"系统"));
    return [NSString stringWithFormat:@"相册写入失败（%@ 错误码 %ld）", domainName, (long)error.code];
}


- (void)save:(NSURL *)fileURL uti:(NSString *)uti pairedVideo:(NSURL *)movie {
    KS999MediaItem *entry = self.items[self.item];
    BOOL live = entry.kind == KS999MediaLivePhoto;
    BOOL isVideo = entry.kind == KS999MediaVideo;
    if (live != (movie != nil) || (live && ![PHAssetCreationRequest supportsAssetResourceTypes:
            @[@(PHAssetResourceTypePhoto), @(PHAssetResourceTypePairedVideo)]])) {
        self.lastFailure = @"系统不支持这组实况资源";
        [NSFileManager.defaultManager removeItemAtURL:fileURL error:NULL];
        if (movie) [NSFileManager.defaultManager removeItemAtURL:movie error:NULL];
        [self advance];
        [self next];
        return;
    }
    self.saving = YES;
    PHAssetResourceType resourceType = isVideo ? PHAssetResourceTypeVideo : PHAssetResourceTypePhoto;
    PHAssetResourceCreationOptions *options = [PHAssetResourceCreationOptions new];
    options.uniformTypeIdentifier = uti;
    options.originalFilename = fileURL.lastPathComponent;
    [PHPhotoLibrary.sharedPhotoLibrary performChanges:^{
        PHAssetCreationRequest *asset = [PHAssetCreationRequest creationRequestForAsset];
        [asset addResourceWithType:resourceType fileURL:fileURL options:options];
        if (movie) [asset addResourceWithType:PHAssetResourceTypePairedVideo fileURL:movie options:nil];
    } completionHandler:^(BOOL success, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.saving = NO;
            [NSFileManager.defaultManager removeItemAtURL:fileURL error:NULL];
            if (movie) [NSFileManager.defaultManager removeItemAtURL:movie error:NULL];
            if (success) self.saved += 1;
            else {
                self.lastFailure = photoSaveFailure(error);
                NSUInteger candidateCount = live ? entry.motionURLs.count : entry.urls.count;
                BOOL photoError = error && [error.domain isEqualToString:PHPhotosErrorDomain];
                if (ks999_shouldRetryInvalidPhotoResource(self.cancelled, photoError, error.code,
                                                          self.currentCandidateIndex, candidateCount)) {
                    // The remaining URLs are same-tier originals; retry them before moving on.
                    [self next];
                    return;
                }
            }
            [self advance];
            [self next];
        });
    }];
}

- (void)finish {
    if (self.finished || self.task || self.pairing || self.saving) return;
    self.finished = YES;
    [self.session finishTasksAndInvalidate];
    self.session = nil;
    if (self.temporaryDirectoryURL)
        [NSFileManager.defaultManager removeItemAtURL:self.temporaryDirectoryURL error:NULL];
    NSString *summary = [NSString stringWithFormat:@"%@已保存 %lu/%lu 项到相册", self.cancelled ? @"已取消，" : @"",
                         (unsigned long)self.saved, (unsigned long)self.items.count];
    if (!self.cancelled && self.saved < self.items.count && self.lastFailure)
        summary = [summary stringByAppendingFormat:@"\n%@", self.lastFailure];
    void (^completion)(NSUInteger, NSUInteger, NSString *) = self.completion;
    self.progress = nil;
    self.completion = nil;
    completion(self.saved, self.items.count, summary);
}

- (void)URLSession:(__unused NSURLSession *)session task:(__unused NSURLSessionTask *)task
 willPerformHTTPRedirection:(__unused NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(isSafeHTTPSURL(request.URL) ? request : nil);
}
@end
