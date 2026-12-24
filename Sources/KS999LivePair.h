#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// 一次任务只处理一对本地资源。输出仍在调用方任务目录中，完成回调在主线程且只触发一次。
typedef void (^KS999LiveResult)(NSURL * _Nullable photo, NSURL * _Nullable movie, NSString * _Nullable failure);
@interface KS999LivePair : NSObject
- (void)prepareCover:(NSURL *)cover clip:(NSURL *)clip directory:(NSURL *)directory completion:(KS999LiveResult)completion;
- (void)cancel;
@end
NS_ASSUME_NONNULL_END
