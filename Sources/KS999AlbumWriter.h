#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface KS999AlbumWriter : NSObject

- (void)startWithSources:(NSArray<NSArray<NSURL *> *> *)sources
                  videos:(NSIndexSet *)videos
                 progress:(void (^)(NSUInteger done, NSUInteger total))progress
              completion:(void (^)(NSUInteger saved, NSUInteger total, NSString *message))completion;

- (void)cancel;

@end

NS_ASSUME_NONNULL_END
