#import "KS999AlbumWriter.h"
#import "KS999ShareSavePolicy.h"
#import <AVFoundation/AVFoundation.h>
#import <ImageIO/ImageIO.h>
#import <Photos/Photos.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <string.h>

// 一次性写入器：每次只保留一个原文件。状态只在主线程修改；下载回调在线程池验文件。
@interface KS999AlbumWriter () <NSURLSessionTaskDelegate>
@property(nonatomic, copy) NSArray<NSArray<NSURL *> *> *sources;
@property(nonatomic, copy) NSIndexSet *videos;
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

// 删除 HTTP 包装但不修改媒体内容；字节类型优先于 CDN URL 后缀及 MIME 猜测。
static NSString *imageType(NSURL *file) {
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)file, NULL);
    if (!src) return nil;
    NSString *type = nil;
    if (CGImageSourceGetCount(src) && CGImageSourceGetStatus(src) == kCGImageStatusComplete)
        type = [(__bridge NSString *)CGImageSourceGetType(src) copy];
    CFRelease(src);
    return type;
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
static NSURL *claimFile(NSURL *temp, NSURL *directory, BOOL video, NSString **outType) {
    if (!temp.isFileURL) return nil;
    NSString *uti = video ? movieType(temp) : imageType(temp);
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
- (void)startWithSources:(NSArray<NSArray<NSURL *> *> *)sources videos:(NSIndexSet *)videos
                 progress:(void (^)(NSUInteger, NSUInteger))progress
               completion:(void (^)(NSUInteger, NSUInteger, NSString *))completion {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self startWithSources:sources videos:videos progress:progress completion:completion];
        });
        return;
    }
    if (self.started) { completion(0, sources.count, @"已有保存任务"); return; }
    self.started = YES;
    self.sources = [[NSArray alloc] initWithArray:sources copyItems:YES];
    self.videos = videos;
    self.progress = progress;
    self.completion = completion;
    self.progress(0, sources.count);
    if (self.finished) return;
    NSString *usage = [NSBundle.mainBundle objectForInfoDictionaryKey:@"NSPhotoLibraryAddUsageDescription"];
    if (!sources.count || ![usage isKindOfClass:NSString.class] || !usage.length) {
        self.lastFailure = sources.count ? @"快手缺少相册添加权限说明" : @"没有可保存的资源";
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
    // 系统已接收的事务不能撤销，等待其回执后再删除该文件。
    if (!self.saving && !self.task) [self finish];
}

- (void)advance {
    self.item += 1;
    self.currentCandidateIndex = 0;
    self.progress(self.item, self.sources.count);
}

- (void)recordCandidateFailureForURL:(__unused NSURL *)url reason:(NSString *)reason {
    self.lastFailure = reason;
    [self next];
}

- (void)next {
    if (self.finished || self.saving || self.task) return;
    NSURL *url = nil;
    while (!self.cancelled && self.item < self.sources.count) {
        NSArray *candidates = self.sources[self.item];
        if (self.currentCandidateIndex >= candidates.count) {
            if (!candidates.count) self.lastFailure = @"部分作品没有可用资源";
            [self advance];
            continue;
        }
        url = candidates[self.currentCandidateIndex];
        self.currentCandidateIndex += 1;
        if (isSafeHTTPSURL(url)) break;
        url = nil;
    }
    if (self.cancelled || self.item == self.sources.count || !url) { [self finish]; return; }
    NSURL *dir = self.temporaryDirectoryURL;
    BOOL isVideo = [self.videos containsIndex:self.item];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPShouldHandleCookies = NO;
    __weak typeof(self) weakSelf = self;
    self.task = [self.session downloadTaskWithRequest:request completionHandler:^(NSURL *temp, NSURLResponse *response, NSError *error) {
        NSHTTPURLResponse *httpResponse = [response isKindOfClass:NSHTTPURLResponse.class] ? (id)response : nil;
        NSURL *file = nil;
        NSString *type = nil;
        if (!error && isSafeHTTPSURL(httpResponse.URL) && httpResponse.statusCode == 200) {
            @try { file = claimFile(temp, dir, isVideo, &type); }
            @catch (__unused NSException *exception) { file = nil; }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            KS999AlbumWriter *job = weakSelf;
            if (!job || job.finished) return;
            job.task = nil;
            if (job.cancelled) { [job finish]; return; }
            if (!file) {
                NSString *failure = error ? @"下载失败，请检查网络" : @"资源已过期或格式不受支持";
                [job recordCandidateFailureForURL:url reason:failure];
                return;
            }
            [job save:file uti:type isVideo:isVideo];
        });
    }];
    [self.task resume];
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
    return @"相册写入失败，请检查格式、权限和剩余空间";
}


- (void)save:(NSURL *)fileURL uti:(NSString *)uti isVideo:(BOOL)isVideo {
    self.saving = YES;
    PHAssetResourceType resourceType = isVideo ? PHAssetResourceTypeVideo : PHAssetResourceTypePhoto;
    PHAssetResourceCreationOptions *options = [PHAssetResourceCreationOptions new];
    options.uniformTypeIdentifier = uti;
    options.originalFilename = fileURL.lastPathComponent;
    [PHPhotoLibrary.sharedPhotoLibrary performChanges:^{
        PHAssetCreationRequest *asset = [PHAssetCreationRequest creationRequestForAsset];
        [asset addResourceWithType:resourceType fileURL:fileURL options:options];
    } completionHandler:^(BOOL success, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.saving = NO;
            [NSFileManager.defaultManager removeItemAtURL:fileURL error:NULL];
            if (success) self.saved += 1;
            else {
                self.lastFailure = photoSaveFailure(error);
                NSUInteger candidateCount = self.item < self.sources.count ? self.sources[self.item].count : 0;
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
    if (self.finished || self.task || self.saving) return;
    self.finished = YES;
    [self.session finishTasksAndInvalidate];
    self.session = nil;
    if (self.temporaryDirectoryURL)
        [NSFileManager.defaultManager removeItemAtURL:self.temporaryDirectoryURL error:NULL];
    NSString *summary = [NSString stringWithFormat:@"%@已保存 %lu/%lu 项到相册", self.cancelled ? @"已取消，" : @"",
                         (unsigned long)self.saved, (unsigned long)self.sources.count];
    if (!self.cancelled && self.saved < self.sources.count && self.lastFailure)
        summary = [summary stringByAppendingFormat:@"\n%@", self.lastFailure];
    void (^completion)(NSUInteger, NSUInteger, NSString *) = self.completion;
    self.progress = nil;
    self.completion = nil;
    completion(self.saved, self.sources.count, summary);
}

- (void)URLSession:(__unused NSURLSession *)session task:(__unused NSURLSessionTask *)task
 willPerformHTTPRedirection:(__unused NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest *))completionHandler {
    completionHandler(isSafeHTTPSURL(request.URL) ? request : nil);
}
@end
