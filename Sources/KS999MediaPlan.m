#import "KS999MediaPlan.h"
#import "KS999ShareSavePolicy.h"
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <string.h>

@interface KS999MediaPlan ()
@property(nonatomic, copy, readwrite) NSArray<NSArray<NSURL *> *> *sources;
@property(nonatomic, copy, readwrite) NSIndexSet *videos;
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
static KS999Quality qualityOf(id rep) {
    return (KS999Quality){ metric(rep,@"width"), metric(rep,@"height"),
                           metric(rep,@"avgBitrate"), metric(rep,@"quality"), metric(rep,@"maxBitrate") };
}
static void appendStream(NSMutableOrderedSet<NSURL *> *urls, id stream) {
    if (!named(stream,@"KSVideoStream") || [field(stream,@"useVipRep") boolValue]) return;
    NSArray *reps = array(field(stream,@"representations"));
    NSMutableArray *ranked = [NSMutableArray array];
    for (id rep in reps) {
        if (![rep isKindOfClass:NSDictionary.class] && !named(rep,@"KSVideoStreamReprestion")) continue;
        if (directRep(rep)) [ranked addObject:rep];
    }
    [ranked sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(id a, id b) {
        return (NSComparisonResult)ks999_compareQuality(qualityOf(a), qualityOf(b));
    }];
    if (!ranked.count) return;
    KS999Quality best = qualityOf(ranked.firstObject);
    for (id rep in ranked) {
        if (ks999_compareQuality(qualityOf(rep), best) != 0) break;
        appendURLs(urls, rep, YES);
    }
}
static NSArray *videoFiles(id meta) {
    // 不走二次合成的分享下载地址。清晰度表存在时只保留最高档和该档备用 CDN。
    NSMutableOrderedSet *urls = [NSMutableOrderedSet orderedSet];
    id stream = field(meta,@"videoStream");
    if (array(field(stream,@"representations")).count) {
        appendStream(urls,stream);
        return urls.array;
    }
    // 无分档表的旧作品只用主媒体地址，不拼接、截帧或重编码。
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
static NSArray *stillFiles(id feed, id raw, BOOL single) {
    NSMutableOrderedSet *originals = [NSMutableOrderedSet orderedSet];
    if (single) appendURLs(originals, field(feed,@"originUrls"), NO);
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
    appendURLs(best, field(feed,@"originUrls"), NO);
    if (best.count) return best.array;
    appendURLs(best, field(feed,@"getFourKSingleImageUrls"), NO);
    appendURLs(best, field(feed,@"get4KSingleImageUrl"), NO);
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
    NSMutableArray *items = [NSMutableArray array];
    NSMutableIndexSet *videos = [NSMutableIndexSet indexSet];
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
            BOOL motion = known && [field(info,@"isLivePhoto") boolValue];
            if (motion || (hasLive && !known && count == 1)) {
                NSMutableOrderedSet *clips = [NSMutableOrderedSet orderedSet];
                if (motion) appendStream(clips, field(info,@"livePhotoStream"));
                if (!clips.count && count == 1 && live) appendStream(clips, field(meta,@"videoStream"));
                [items addObject:clips.array];
                [videos addIndex:i];
            } else if (hasLive && !known && liveInfos.count != count) {
                [items addObject:@[]];
            } else {
                NSArray *urls = stillFiles(feed, raw, count == 1);
                gif |= animatedURLs(urls);
                [items addObject:urls];
            }
        }
        title = count > 1 ? @"图集" : (videos.count ? @"实况片段" : (gif ? @"动图" : @"图片"));
    } else if (video) {
        [items addObject:videoFiles(meta)];
        [videos addIndex:0];
        title = @"视频";
    } else if (image) {
        NSArray *urls = stillFiles(feed, nil, YES);
        [items addObject:urls];
        title = animatedURLs(urls) ? @"动图" : @"图片";
    } else return nil;
    KS999MediaPlan *plan = [KS999MediaPlan new];
    plan.title = title;
    plan.sources = items;
    plan.videos = videos;
    return plan;
}
@end
