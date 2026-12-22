#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Ordered, unmodified HTTPS candidates. Empty items deliberately preserve atlas indices.
/// Planning does not grant download permission; the caller must verify native save eligibility.
@interface KS999MediaPlan : NSObject
+ (nullable instancetype)planForFeed:(id)feed;
@property (nonatomic, readonly, copy) NSArray<NSArray<NSURL *> *> *sources;
@property (nonatomic, readonly, copy) NSIndexSet *videos;
@property (nonatomic, readonly, copy) NSString *title;
@end

NS_ASSUME_NONNULL_END
