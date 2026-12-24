#import "KS999MediaPlan.h"
#import "KS999ShareSavePolicy.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <string.h>

@implementation KS999MediaItem
- (instancetype)initWithKind:(KS999MediaKind)kind urls:(NSArray<NSURL *> *)urls motion:(NSArray<NSURL *> *)motion {
    if ((self = [super init])) {
        _kind = kind;
        _urls = [urls copy] ?: @[];
        _motionURLs = [motion copy] ?: @[];
    }
    return self;
}
- (BOOL)available {
    return self.urls.count && (self.kind != KS999MediaLivePhoto || self.motionURLs.count);
}
@end

@interface KS999MediaPlan ()
@property(nonatomic, copy, readwrite) NSArray<KS999MediaItem *> *items;
@property(nonatomic, copy, readwrite) NSString *title;
@end

// 10137 现场：普通视频的 representations、main_mv_urls 均为字典数组；
// 10129 另声明 KSVideoStreamReprestion。只读取明确字段，不用 KVC 或遍历属性。
static BOOL named(id object, NSString *name) {
    Class cls = NSClassFromString(name);
    return cls && [object isKindOfClass:cls];
}
static id field(id object, NSString *name) {
    if (!object) return nil;
    if ([object isKindOfClass:NSDictionary.class]) {
        id value = [object objectForKey:name];
        return value == NSNull.null ? nil : value;
    }
    SEL sel = NSSelectorFromString(name);
    Method method = class_getInstanceMethod(object_getClass(object), sel);
    const char *types = method ? method_getTypeEncoding(method) : NULL;
    if (!types) return nil;
    if (!strcmp(types, "@16@0:8")) return ((id (*)(id,SEL))objc_msgSend)(object,sel);
    if (!strcmp(types, "B16@0:8")) return @(((BOOL (*)(id,SEL))objc_msgSend)(object,sel));
    if (!strcmp(types, "q16@0:8")) return @(((long long (*)(id,SEL))objc_msgSend)(object,sel));
    if (!strcmp(types, "d16@0:8")) return @(((double (*)(id,SEL))objc_msgSend)(object,sel));
    return nil;
}
static NSArray *array(id value) { return [value isKindOfClass:NSArray.class] ? value : nil; }
static double metric(id rep, NSString *name) {
    id number = field(rep, name);
    if (![number isKindOfClass:NSNumber.class] && ![number isKindOfClass:NSString.class]) return 0;
    double n = [number doubleValue];
    return isfinite(n) && n > 0 && n <= 1e10 ? n : 0;
}
static NSURL *mediaURL(id value) {
    if (named(value,@"KSUPicUrl") || named(value,@"KSUCdnUrl")) value = field(value,@"URL");
    if ([value isKindOfClass:NSDictionary.class]) value = field(value,@"url");
    NSURL *url = [value isKindOfClass:NSURL.class] ? value :
        ([value isKindOfClass:NSString.class] ? [NSURL URLWithString:value] : nil);
    if ([url.scheme.lowercaseString isEqualToString:@"http"]) {
        // 10137 实测原始 CDN 地址为 HTTP。只替换协议，保留完整路径、转义和查询串。
        NSString *raw = url.absoluteString;
        if (raw.length <= 7 || ![[[raw substringToIndex:7] lowercaseString] isEqualToString:@"http://"]) return nil;
        url = [NSURL URLWithString:[@"https" stringByAppendingString:[raw substringFromIndex:4]]];
    }
    if (![url.scheme.lowercaseString isEqualToString:@"https"] || !url.host.length ||
        url.user.length || url.password.length) return nil;
    return url;
}
static BOOL directRep(id item) {
    id hidden = field(item,@"hidden"), slices = field(item,@"m3u8Slice");
    if (hidden && (![hidden respondsToSelector:@selector(boolValue)] || [hidden boolValue])) return NO;
    return !slices || ([slices isKindOfClass:NSString.class] && ![slices length]);
}
static void appendURLs(NSMutableOrderedSet<NSURL *> *urls, id value, BOOL video) {
    if (!value) return;
    for (id item in array(value) ?: @[value]) {
        BOOL rep = [item isKindOfClass:NSDictionary.class] || named(item,@"KSVideoStreamReprestion");
        if (rep && !directRep(item)) continue;
        id main = rep ? field(item,@"url") : item;
        NSArray *backup = rep ? array(field(item,@"backupUrl")) : nil;
        for (NSUInteger slot = 0; slot <= backup.count; ++slot) {
            NSURL *url = mediaURL(slot ? backup[slot-1] : main);
            if (!url) continue;
            if (video && [@[@"m3u8",@"m3u",@"mpd",@"m4s",@"ts",@"m4a",@"mp3",@"aac"]
                    containsObject:url.pathExtension.lowercaseString]) continue;
            [urls addObject:url];
        }
    }
}
// 同一分辨率同一码率时，60fps 与 HEVC/HDR 更高；只读分档自带的字段，不猜编码。
static double codecRank(id rep) {
    id value = field(rep,@"codecs");
    NSString *name = [value isKindOfClass:NSString.class] ? value : nil;
    if (!name.length) {
        value = field(rep,@"qualityType");
        if ([value isKindOfClass:NSString.class]) name = value;
    }
    name = name.lowercaseString;
    if (!name.length) return 0;
    if ([name containsString:@"265"] || [name containsString:@"hevc"] || [name containsString:@"hdr"]) return 3;
    if ([name containsString:@"av1"]) return 2.5;
    if ([name containsString:@"264"] || [name containsString:@"avc"]) return 2;
    return 1;
}
static KS999Quality qualityOf(id rep) {
    return (KS999Quality){ metric(rep,@"width"), metric(rep,@"height"),
                           metric(rep,@"avgBitrate"), metric(rep,@"quality"), metric(rep,@"maxBitrate"),
                           metric(rep,@"frameRate"), codecRank(rep) };
}
static void appendOfficialDownload(NSMutableOrderedSet<NSURL *> *urls, id feed, BOOL video) {
    id response = field(feed,@"photoDownloadResponse");
    if (!response) return;
    // 快手自带下载响应里的地址排在最前面，但仍放在已选档之后，不覆盖画质排序。
    appendURLs(urls, field(response,@"downloadUrls"), video);
    appendURLs(urls, field(response,@"downloadUrl"), video);
}
// 只在有完整文件的候选中选最高档。各分档可能同时包含播放列表或失效的空地址。
static BOOL appendStream(NSMutableOrderedSet<NSURL *> *urls, id stream, BOOL *knownSize) {
    if (!stream) return YES;
    if (!named(stream,@"KSVideoStream")) return NO;
    KS999Quality best = {0};
    for (id rep in array(field(stream,@"representations"))) {
        if (![rep isKindOfClass:NSDictionary.class] && !named(rep,@"KSVideoStreamReprestion")) continue;
        KS999Quality rank = qualityOf(rep);
        int order = urls.count ? ks999_compareQuality(rank,best) : -1;
        if (order > 0) continue;
        NSMutableOrderedSet<NSURL *> *files = [NSMutableOrderedSet orderedSet];
        appendURLs(files, rep, YES);
        if (!files.count) continue;
        if (order < 0) {
            [urls removeAllObjects];
            best = rank;
        }
        [urls unionOrderedSet:files];
    }
    if (knownSize) *knownSize = best.width > 0 && best.height > 0;
    return YES;
}

static NSArray *videoFiles(id feed, id meta, BOOL *knownSize) {
    NSMutableOrderedSet<NSURL *> *urls = [NSMutableOrderedSet orderedSet];
    // 限制适用于整个流，不能把受限和无直链混为一谈。
    if (!appendStream(urls,field(meta,@"videoStream"),knownSize)) return @[];
    // 已选最高档之后继续挂官方下载响应与快手聚合的可播地址，作为同作品备用；
    // 这些地址覆盖多档，只在前面失败时才会被尝试。
    appendOfficialDownload(urls, feed, YES);
    appendURLs(urls,field(feed,@"ks_playableAVResourceURL"),YES);
    appendURLs(urls,field(feed,@"ks_playableAVResourceURLs"),YES);
    appendURLs(urls,field(field(meta,@"videoStream"),@"urls"),YES);
    if (urls.count) return urls.array;
    // 10137 实测：三个分档全是 m3u8，主媒体仍有两条 MP4。只取本作品主文件，
    // 不把播放列表、音轨或封面当视频；已有最高档时，写入失败也不会转入这里。
    appendURLs(urls,field(meta,@"main_mv_urls"),YES);
    if (!urls.count) appendURLs(urls,field(meta,@"main_mv_urls_h265"),YES);
    if (!urls.count) appendURLs(urls,field(meta,@"main_mv_url"),YES);
    return urls.array;
}

static BOOL animatedURLs(NSArray<NSURL *> *urls) {
    for (NSURL *url in urls) {
        NSString *ext = url.pathExtension.lowercaseString;
        if ([ext isEqualToString:@"gif"] || [ext isEqualToString:@"apng"]) return YES;
    }
    return NO;
}
// 公开下载工具把图集原图还原为 `https://{cdn}{list[i]}`；10129 声明同名 cdnList/list，
// 只有两张表数量与页数一致时才按下标拼接，避免串页。
static NSArray *atlasCDNFiles(id feed, NSUInteger page, NSUInteger pages) {
    id atlas = field(field(feed,@"ext_params"),@"atlas");
    NSArray *hosts = array(field(atlas,@"cdnList")), *paths = array(field(atlas,@"list"));
    if (!pages || page >= pages || hosts.count != pages || paths.count != pages) return @[];
    NSString *host = [hosts[page] isKindOfClass:NSString.class] ? hosts[page] : nil;
    NSString *path = [paths[page] isKindOfClass:NSString.class] ? paths[page] : nil;
    if (!host.length || !path.length) return @[];
    if (![host containsString:@"://"]) host = [@"https://" stringByAppendingString:host];
    BOOL slash = [host hasSuffix:@"/"] || [path hasPrefix:@"/"];
    NSString *joined = slash ? [host stringByAppendingString:path] :
        [host stringByAppendingFormat:@"/%@", path];
    NSMutableOrderedSet *files = [NSMutableOrderedSet orderedSet];
    appendURLs(files, joined, NO);
    return files.array;
}
static NSArray *stillFiles(id feed, id raw, BOOL single, NSUInteger page, NSUInteger pages) {
    NSMutableOrderedSet *originals = [NSMutableOrderedSet orderedSet];
    NSArray *feedOriginals = array(field(feed,@"originUrls"));
    if (single) {
        appendURLs(originals, feedOriginals, NO);
        appendURLs(originals, atlasCDNFiles(feed, 0, 1), NO);
    } else if (pages && page < pages && feedOriginals.count == pages) {
        // 图集的原图地址逐页对应；数量不吻合时不按下标硬配，避免串页。
        appendURLs(originals, feedOriginals[page], NO);
        appendURLs(originals, atlasCDNFiles(feed, page, pages), NO);
    }
    appendURLs(originals, raw, NO);
    if (single) {
        appendURLs(originals, field(feed,@"main_urls"), NO);
        appendURLs(originals, field(feed,@"main_url"), NO);
    }
    // 有原生动图时不能先下载会丢掉帧的预览图。单图 4K 的多个 CDN 也不是多张图。
    NSMutableOrderedSet *best = [NSMutableOrderedSet orderedSet];
    if (animatedURLs(originals.array)) {
        for (NSURL *url in originals) if (animatedURLs(@[url])) [best addObject:url];
        return best.array;
    }
    if (!single) return originals.array;
    appendURLs(best, feedOriginals, NO);
    if (!best.count) {
        appendURLs(best, field(feed,@"getFourKSingleImageUrls"), NO);
        appendURLs(best, field(feed,@"get4KSingleImageUrl"), NO);
    }
    if (!best.count) appendOfficialDownload(best, feed, NO);
    return best.count ? best.array : originals.array;
}

@implementation KS999MediaPlan
+ (instancetype)planForFeed:(id)feed {
    if (!named(feed,@"KSFeed") || named(feed,@"KSLiveFeed")) return nil;
    BOOL image = [field(feed,@"isImage") boolValue];
    BOOL video = [field(feed,@"isVideo") boolValue];
    BOOL collection = [field(feed,@"isImageCollection") boolValue] || [field(feed,@"isKAtlasPhotos") boolValue];
    BOOL live = [field(feed,@"isLivePhoto") boolValue];
    id meta = field(feed,@"videoMeta");
    BOOL hasLive = live || [field(meta,@"atlasHasLivePhoto") boolValue];
    id atlas = field(field(feed,@"ext_params"),@"atlas");
    NSArray *images = named(atlas,@"KSFeedImageAtlas") ? array(field(atlas,@"ks_imageURLs")) : nil;
    NSArray *liveInfos = array(field(meta,@"atlasLivePhotoInfos"));
    NSMutableArray<KS999MediaItem *> *items = [NSMutableArray array];
    NSString *title;
    if (images.count || collection || hasLive) {
        // 保留每个原始槽位。实况必须能按同一下标对应，不能用相邻帧、配乐或封面顶替。
        NSUInteger count = images.count ?: liveInfos.count;
        if (!count && live && [field(feed,@"isSingleLivePhoto") boolValue]) count = 1;
        if (!count || count > 512) return nil;
        BOOL gif = NO;
        for (NSUInteger i = 0; i < count; i++) {
            id raw = i < images.count ? images[i] : nil;
            id info = liveInfos.count == count ? liveInfos[i] : nil;
            BOOL known = named(info,@"KSFeedAtlasLivePhotoInfo");
            id flag = known ? field(info,@"isLivePhoto") : nil;
            BOOL single = count == 1 && live && [field(feed,@"isSingleLivePhoto") boolValue];
            if ([flag boolValue] || (single && !liveInfos.count)) {
                // 10137：同一页有 ks_imageURLs[i]（KVIF）和 livePhotoStream（MP4）。
                // 只用本页自己的封面与同档动态流。配对失败不能按视频或普通图片保存。
                NSArray *covers = stillFiles(feed, raw, NO, i, count);
                NSMutableOrderedSet *clips = [NSMutableOrderedSet orderedSet];
                BOOL eligible = !info || appendStream(clips,field(info,@"livePhotoStream"),NULL);
                if (eligible && !clips.count && single)
                    eligible = appendStream(clips,field(meta,@"videoStream"),NULL);
                [items addObject:[[KS999MediaItem alloc] initWithKind:KS999MediaLivePhoto urls:covers
                                                               motion:eligible ? clips.array : @[]]];
            } else if (hasLive && (!flag || single)) {
                // 标记冲突或无法判断当前槽位，保留空位，不用相邻页补全。
                [items addObject:[[KS999MediaItem alloc] initWithKind:KS999MediaLivePhoto urls:@[] motion:@[]]];
            } else {
                NSArray *urls = stillFiles(feed, raw, count == 1, i, count);
                gif |= animatedURLs(urls);
                [items addObject:[[KS999MediaItem alloc] initWithKind:KS999MediaImage urls:urls motion:nil]];
            }
        }
        title = count > 1 ? @"图集" : (items.firstObject.kind == KS999MediaLivePhoto ? @"实况照片" : (gif ? @"动图" : @"图片"));
    } else if (video) {
        BOOL knownSize = NO;
        NSArray *urls = videoFiles(feed,meta,&knownSize);
        [items addObject:[[KS999MediaItem alloc] initWithKind:KS999MediaVideo urls:urls motion:nil]];
        title = knownSize ? @"原画视频" : @"视频";
    } else if (image) {
        NSArray *urls = stillFiles(feed, nil, YES, 0, 1);
        [items addObject:[[KS999MediaItem alloc] initWithKind:KS999MediaImage urls:urls motion:nil]];
        title = animatedURLs(urls) ? @"动图" : @"图片";
    } else return nil;
    KS999MediaPlan *plan = [KS999MediaPlan new];
    plan.title = title;
    plan.items = items;
    return plan;
}
@end
