#pragma once
#import "KS999Native.h"

@interface KS999NativeSettingRow : UITableViewCell
@property (nonatomic, strong) KSSettingItemCell *nativeCell;
@property (nonatomic) CGFloat leftInset;
@property (nonatomic) CGFloat rightInset;
@end

FOUNDATION_EXPORT UILabel *ks999_makeSettingsGroupTitle(NSString *title);
FOUNDATION_EXPORT KSSettingItem *ks999_makeNativeSetting(NSString *title, NSString *key,
                                                        BOOL switchRow);
FOUNDATION_EXPORT KSSettingItemCell *ks999_makeNativeSettingCell(KSSettingItem *item,
                                                                NSString *reuseIdentifier);
FOUNDATION_EXPORT KS999NativeSettingRow *ks999_makeNativeSettingRow(KSSettingItem *item,
                                                                   NSString *identifier,
                                                                   BOOL interactive);
