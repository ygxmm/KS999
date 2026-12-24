#import "KS999LivePair.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <ImageIO/ImageIO.h>
#import <Photos/Photos.h>

static NSString *const KS999StillTime = @"com.apple.quicktime.still-image-time";

// 实况封面需要 Apple Maker 17。只有配对副本转为全尺寸 JPEG；普通图和 GIF 不经过这里。
static BOOL makeCover(NSURL *original, NSURL *dest, NSString *identifier) {
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)original, NULL);
    if (!src) return NO;
    BOOL one = CGImageSourceGetCount(src) == 1 && CGImageSourceGetStatus(src) == kCGImageStatusComplete;
    NSDictionary *props = one ? CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src, 0, NULL)) : nil;
    NSNumber *width = props[(__bridge NSString *)kCGImagePropertyPixelWidth];
    NSNumber *height = props[(__bridge NSString *)kCGImagePropertyPixelHeight];
    uint64_t w = width.unsignedLongLongValue, h = height.unsignedLongLongValue;
    BOOL bounded = w && h && w <= 16384 && h <= 16384 && w * h <= 16777216;
    CGImageRef image = bounded ? CGImageSourceCreateImageAtIndex(src, 0, NULL) : NULL;
    CFRelease(src);
    if (!image) return NO;
    NSString *maker = (__bridge NSString *)kCGImagePropertyMakerAppleDictionary;
    NSString *orientation = (__bridge NSString *)kCGImagePropertyOrientation;
    NSDictionary *settings = @{maker: @{@"17": identifier}, orientation: props[orientation] ?: @1,
                               (__bridge NSString *)kCGImageDestinationLossyCompressionQuality: @1.0};
    CGImageDestinationRef out = CGImageDestinationCreateWithURL((__bridge CFURLRef)dest, CFSTR("public.jpeg"), 1, NULL);
    if (out) CGImageDestinationAddImage(out, image, (__bridge CFDictionaryRef)settings);
    CGImageRelease(image);
    BOOL written = out && CGImageDestinationFinalize(out);
    if (out) CFRelease(out);
    if (!written) return NO;
    src = CGImageSourceCreateWithURL((__bridge CFURLRef)dest, NULL);
    if (!src) return NO;
    NSDictionary *check = CGImageSourceGetCount(src) == 1 && CGImageSourceGetStatus(src) == kCGImageStatusComplete ?
        CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(src, 0, NULL)) : nil;
    CFRelease(src);
    return [identifier isEqual:check[maker][@"17"]] && [width isEqual:check[(__bridge NSString *)kCGImagePropertyPixelWidth]] &&
           [height isEqual:check[(__bridge NSString *)kCGImagePropertyPixelHeight]];
}

static AVMutableMetadataItem *pairTag(NSString *key, CFStringRef type, id value) {
    AVMutableMetadataItem *tag = [AVMutableMetadataItem metadataItem];
    tag.keySpace = AVMetadataKeySpaceQuickTimeMetadata;
    tag.key = key;
    tag.dataType = (__bridge NSString *)type;
    tag.value = value;
    return tag;
}

// 每个项目单独的串行队列；请求、写入器和结束标记不跨任务共享。
@implementation KS999LivePair {
    dispatch_queue_t _queue;
    KS999LiveResult _completion;
    NSURL *_photo, *_movie;
    NSString *_identifier;
    AVAssetReader *_reader;
    AVAssetWriter *_writer;
    AVAssetWriterInputMetadataAdaptor *_adaptor;
    NSUInteger _pending;
    PHLivePhotoRequestID _preview;
    CMTime _duration;
    dispatch_time_t _deadline;
}

- (instancetype)init {
    if ((self = [super init])) _queue = dispatch_queue_create("com.ygxmm.ks999.live-pair", DISPATCH_QUEUE_SERIAL);
    return self;
}

- (void)finish:(NSString *)failure {
    if (!_completion) return;
    KS999LiveResult callback = _completion;
    _completion = nil;
    if (_preview != PHLivePhotoRequestIDInvalid) [PHLivePhoto cancelLivePhotoRequestWithRequestID:_preview];
    if (failure) {
        if (_reader.status == AVAssetReaderStatusReading) [_reader cancelReading];
        if (_writer.status == AVAssetWriterStatusWriting) [_writer cancelWriting];
        if (_photo) [NSFileManager.defaultManager removeItemAtURL:_photo error:NULL];
        if (_movie) [NSFileManager.defaultManager removeItemAtURL:_movie error:NULL];
    }
    _adaptor = nil;
    _reader = nil;
    _writer = nil;
    NSURL *photo = failure ? nil : _photo, *movie = failure ? nil : _movie;
    dispatch_async(dispatch_get_main_queue(), ^{ callback(photo, movie, failure); });
}

- (void)cancel {
    dispatch_async(_queue, ^{ [self finish:@"已取消"]; });
}

- (BOOL)active {
    if (!_completion) return NO;
    if (dispatch_time(DISPATCH_TIME_NOW, 0) >= _deadline) [self finish:@"实况配对超时"];
    else if (_reader.status == AVAssetReaderStatusFailed || _reader.status == AVAssetReaderStatusCancelled)
        [self finish:@"读取实况片段失败"];
    else if (_writer.status == AVAssetWriterStatusFailed || _writer.status == AVAssetWriterStatusCancelled)
        [self finish:@"写入实况 MOV 失败"];
    return _completion != nil;
}

// 仅验证任务目录内的临时文件，不访问相册。忽略降级预览，要求系统返回可用的完整实况。
- (void)verifyOutput {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:_movie options:nil];
    NSArray *tags = [AVMetadataItem metadataItemsFromArray:[asset metadataForFormat:AVMetadataFormatQuickTimeMetadata]
                                     filteredByIdentifier:AVMetadataIdentifierQuickTimeMetadataContentIdentifier];
    AVMetadataItem *tag = tags.firstObject;
    if (tags.count != 1 || ![tag.stringValue isEqualToString:_identifier] ||
        ![asset tracksWithMediaType:AVMediaTypeVideo].count || ![asset tracksWithMediaType:AVMediaTypeMetadata].count) {
        [self finish:@"实况 MOV 配对标记不完整"];
        return;
    }
    __weak typeof(self) weakSelf = self;
    dispatch_queue_t queue = _queue;
    _preview = [PHLivePhoto requestLivePhotoWithResourceFileURLs:@[_photo, _movie] placeholderImage:nil
        targetSize:CGSizeZero contentMode:PHImageContentModeAspectFit resultHandler:^(PHLivePhoto *result, NSDictionary *info) {
            BOOL failed = info[PHLivePhotoInfoErrorKey] != nil || [info[PHLivePhotoInfoCancelledKey] boolValue];
            if (!failed && [info[PHLivePhotoInfoIsDegradedKey] boolValue]) return;
            BOOL success = result != nil && !failed;
            dispatch_async(queue, ^{
                KS999LivePair *job = weakSelf;
                if (!job || !job->_completion) return;
                job->_preview = PHLivePhotoRequestIDInvalid;
                [job finish:success ? nil : @"系统未识别为实况照片"];
            });
        }];
}

- (void)endTrack:(AVAssetWriterInput *)input {
    [input markAsFinished];
    if (--_pending) return;
    if (_reader.status != AVAssetReaderStatusCompleted) { [self finish:@"实况片段读取不完整"]; return; }
    [_writer endSessionAtSourceTime:_duration];
    __weak typeof(self) weakSelf = self;
    dispatch_queue_t queue = _queue;
    [_writer finishWritingWithCompletionHandler:^{
        dispatch_async(queue, ^{
            KS999LivePair *job = weakSelf;
            if (![job active]) return;
            if (job->_writer.status != AVAssetWriterStatusCompleted) { [job finish:@"实况封装未完成"]; return; }
            @try { [job verifyOutput]; }
            @catch (__unused NSException *exception) { [job finish:@"实况配对校验失败"]; }
        });
    }];
}

- (void)pump:(AVAssetReaderTrackOutput *)source to:(AVAssetWriterInput *)dest {
    __weak typeof(self) weakSelf = self;
    __weak AVAssetWriterInput *weakInput = dest;
    __block BOOL seen = NO, ended = NO;
    [dest requestMediaDataWhenReadyOnQueue:_queue usingBlock:^{
        KS999LivePair *job = weakSelf;
        AVAssetWriterInput *input = weakInput;
        @try {
            while (!ended && [job active] && input.readyForMoreMediaData) {
                @autoreleasepool {
                    id sample = CFBridgingRelease([source copyNextSampleBuffer]);
                    if (!sample) {
                        ended = YES;
                        if (![job active]) return;
                        if (!seen) [job finish:@"实况片段缺少有效数据"];
                        else [job endTrack:input];
                        return;
                    }
                    if (![input appendSampleBuffer:(__bridge CMSampleBufferRef)sample]) {
                        [job finish:@"实况音视频轨写入失败"];
                        return;
                    }
                    seen = YES;
                }
            }
        } @catch (__unused NSException *exception) { [job finish:@"实况音视频轨不兼容"]; }
    }];
}

- (BOOL)addMarkerTrack {
    NSArray *specs = @[@{
        (__bridge NSString *)kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier: [@"mdta/" stringByAppendingString:KS999StillTime],
        (__bridge NSString *)kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType: (__bridge NSString *)kCMMetadataBaseDataType_SInt8
    }];
    CMFormatDescriptionRef format = NULL;
    OSStatus status = CMMetadataFormatDescriptionCreateWithMetadataSpecifications(kCFAllocatorDefault,
        kCMMetadataFormatType_Boxed, (__bridge CFArrayRef)specs, &format);
    if (status || !format) return NO;
    AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeMetadata
        outputSettings:nil sourceFormatHint:format];
    CFRelease(format);
    if (!input || ![_writer canAddInput:input]) return NO;
    _adaptor = [[AVAssetWriterInputMetadataAdaptor alloc] initWithAssetWriterInput:input];
    [_writer addInput:input];
    return _adaptor != nil;
}

- (void)writeClip:(NSURL *)url {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:@{AVURLAssetPreferPreciseDurationAndTimingKey:@YES}];
    _duration = asset.duration;
    AVAssetTrack *primary = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
    if (asset.hasProtectedContent || !primary || !CMTIME_IS_NUMERIC(_duration) || CMTimeCompare(_duration, kCMTimeZero) <= 0 ||
        !CMTIME_IS_NUMERIC(primary.timeRange.start) || CMTimeCompare(primary.timeRange.start, _duration) >= 0) {
        [self finish:@"实况片段不可用"];
        return;
    }
    _reader = [[AVAssetReader alloc] initWithAsset:asset error:NULL];
    _writer = [[AVAssetWriter alloc] initWithURL:_movie fileType:AVFileTypeQuickTimeMovie error:NULL];
    if (!_reader || !_writer) { [self finish:@"无法创建实况 MOV"]; return; }
    _writer.metadata = @[pairTag(AVMetadataQuickTimeMetadataKeyContentIdentifier, kCMMetadataBaseDataType_UTF8, _identifier)];
    NSMutableArray<AVAssetReaderTrackOutput *> *sources = [NSMutableArray array];
    NSMutableArray<AVAssetWriterInput *> *inputs = [NSMutableArray array];
    // 视频、音频均复制压缩样本，沿用方向和时间戳，不重新编码或切短原动态片段。
    for (AVAssetTrack *track in asset.tracks) {
        BOOL video = [track.mediaType isEqualToString:AVMediaTypeVideo];
        if (!video && ![track.mediaType isEqualToString:AVMediaTypeAudio]) continue;
        CMFormatDescriptionRef hint = (__bridge CMFormatDescriptionRef)track.formatDescriptions.firstObject;
        if (!hint) { [self finish:@"实况轨道缺少格式信息"]; return; }
        AVAssetReaderTrackOutput *output = [AVAssetReaderTrackOutput assetReaderTrackOutputWithTrack:track outputSettings:nil];
        output.alwaysCopiesSampleData = NO;
        AVAssetWriterInput *input = [AVAssetWriterInput assetWriterInputWithMediaType:track.mediaType outputSettings:nil sourceFormatHint:hint];
        if (video) {
            input.transform = track.preferredTransform;
            if (track.naturalTimeScale > 0) input.mediaTimeScale = track.naturalTimeScale;
        } else input.preferredVolume = track.preferredVolume;
        if (![_reader canAddOutput:output] || ![_writer canAddInput:input]) { [self finish:@"实况轨道不支持原样封装"]; return; }
        [_reader addOutput:output];
        [_writer addInput:input];
        [sources addObject:output];
        [inputs addObject:input];
    }
    if (!inputs.count || ![self addMarkerTrack] || ![_writer startWriting]) { [self finish:@"无法写入实况时间轨"]; return; }
    [_writer startSessionAtSourceTime:kCMTimeZero];
    if (![_reader startReading]) { [self finish:@"无法读取实况片段"]; return; }
    // 没有已核实的快手封面时间偏移，使用主视频轨的有效起点作为实况锚点。
    CMTime start = CMTimeMaximum(kCMTimeZero, primary.timeRange.start);
    CMTime length = CMTimeMinimum(CMTimeMake(1, 600), CMTimeSubtract(_duration, start));
    AVMetadataItem *tag = pairTag(KS999StillTime, kCMMetadataBaseDataType_SInt8, @(-1));
    AVTimedMetadataGroup *group = [[AVTimedMetadataGroup alloc] initWithItems:@[tag] timeRange:CMTimeRangeMake(start, length)];
    _pending = inputs.count + 1;
    __weak typeof(self) weakSelf = self;
    __block BOOL marked = NO;
    [_adaptor.assetWriterInput requestMediaDataWhenReadyOnQueue:_queue usingBlock:^{
        KS999LivePair *job = weakSelf;
        if (marked || ![job active]) return;
        @try {
            AVAssetWriterInput *input = job->_adaptor.assetWriterInput;
            if (!input.readyForMoreMediaData) return;
            marked = YES;
            if ([job->_adaptor appendTimedMetadataGroup:group]) [job endTrack:input];
            else [job finish:@"实况时间标记写入失败"];
        } @catch (__unused NSException *exception) { [job finish:@"实况时间标记不兼容"]; }
    }];
    for (NSUInteger i = 0; i < inputs.count; i++) [self pump:sources[i] to:inputs[i]];
}

- (void)prepareCover:(NSURL *)cover clip:(NSURL *)clip directory:(NSURL *)directory completion:(KS999LiveResult)completion {
    dispatch_async(_queue, ^{
        self->_completion = [completion copy];
        self->_deadline = dispatch_time(DISPATCH_TIME_NOW, 60 * NSEC_PER_SEC);
        __weak typeof(self) weakSelf = self;
        dispatch_after(self->_deadline, self->_queue, ^{ [weakSelf finish:@"实况配对超时"]; });
        @try {
            self->_identifier = NSUUID.UUID.UUIDString;
            self->_photo = [directory URLByAppendingPathComponent:[self->_identifier stringByAppendingPathExtension:@"jpg"]];
            self->_movie = [directory URLByAppendingPathComponent:[self->_identifier stringByAppendingPathExtension:@"mov"]];
            @autoreleasepool {
                if (!makeCover(cover, self->_photo, self->_identifier)) { [self finish:@"实况封面配对失败"]; return; }
            }
            if ([self active]) [self writeClip:clip];
        } @catch (__unused NSException *exception) { [self finish:@"实况资源格式不兼容"]; }
    });
}
@end
