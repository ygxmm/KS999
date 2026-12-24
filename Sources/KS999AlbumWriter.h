#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@class KS999MediaItem;
@interface KS999AlbumWriter : NSObject

- (void)startWithItems:(NSArray<KS999MediaItem *> *)items
                 progress:(void (^)(NSUInteger done, NSUInteger total))progress
              completion:(void (^)(NSUInteger saved, NSUInteger total, NSString *message))completion;

- (void)cancel;

@end

NS_ASSUME_NONNULL_END
