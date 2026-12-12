#pragma once
#import <Foundation/Foundation.h>

// Runtime aliases only; no private class symbol is linked. Verified 10118 getters:
// objects @16@0:8, bottomBizType q16@0:8, reloadData v16@0:8.
@interface KS999HotEntryInfo : NSObject
@property (nonatomic, readonly) long long bottomBizType;
@end
@interface KS999HotEntryMeta : NSObject
@property (nonatomic, readonly) KS999HotEntryInfo *bottomEntryInfo;
@end
@interface KS999HotEntryFeed : NSObject
@property (nonatomic, readonly) KS999HotEntryMeta *photoMeta;
@end
@interface KS999HotEntryModel : NSObject
@end
@interface KS999HotEntryGroup : NSObject
@property (nonatomic, readonly) NSArray *providers;
- (void)reloadData;
@end
@interface KS999HotEntryProvider : NSObject
@property (nonatomic, readonly) KS999HotEntryFeed *feed;
@property (nonatomic, readonly) KS999HotEntryModel *elementModel;
@property (nonatomic, readonly) KS999HotEntryGroup *modelListener;
- (id)getModel;
@end
