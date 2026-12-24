#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// 每张图与同下标的动态片段必须作为一个项目传递，不能拆成两组独立的页码。
typedef NS_ENUM(NSUInteger, KS999MediaKind) {
    KS999MediaImage, KS999MediaVideo, KS999MediaLivePhoto
};

@interface KS999MediaItem : NSObject
@property (nonatomic, readonly) KS999MediaKind kind;
@property (nonatomic, readonly, copy) NSArray<NSURL *> *urls;
@property (nonatomic, readonly, copy) NSArray<NSURL *> *motionURLs;
@property (nonatomic, readonly) BOOL available;
@end

// 缺失资源保留原槽位。原生授权条件仍由调用方确认。
@interface KS999MediaPlan : NSObject
+ (nullable instancetype)planForFeed:(id)feed;
@property (nonatomic, readonly, copy) NSArray<KS999MediaItem *> *items;
@property (nonatomic, readonly, copy) NSString *title;
@end

NS_ASSUME_NONNULL_END
