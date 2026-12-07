#import "KS999NativeFactory.h"
#import "KS999SettingsController.h"

@implementation KS999NativeSettingRow
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.contentView.bounds);
    if (width <= self.leftInset + self.rightInset) return;
    self.nativeCell.frame = CGRectMake(self.leftInset, 0,
        width - self.leftInset - self.rightInset, CGRectGetHeight(self.contentView.bounds));
}
- (void)setHighlighted:(BOOL)highlighted animated:(BOOL)animated {
    [super setHighlighted:highlighted animated:animated];
    [self.nativeCell setHighlighted:highlighted animated:animated];
}
@end

UILabel *ks999_makeSettingsGroupTitle(NSString *title) {
    UILabel *label = [UILabel new];
    label.text = title;
    label.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline]
        scaledFontForFont:[UIFont systemFontOfSize:14]];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = UIColor.secondaryLabelColor;
    label.accessibilityTraits |= UIAccessibilityTraitHeader;
    return label;
}

KSSettingItem *ks999_makeNativeSetting(NSString *title, NSString *key, BOOL switchRow) {
    if (!ks999_nativeSettingsAvailable()) return nil;
    Class itemClass = NSClassFromString(@"KSSettingItem");
    KSSettingItem *item = [[itemClass alloc] init];
    item.title = title;
    item.settingKey = key;
    item.usesCardStyle = YES;
    item.firstInCard = YES;
    item.lastInCard = YES;
    item.cardShowsSeparator = NO;
    if (switchRow) {
        // Native type 5 is the switch-only row in build 10112. The feature
        // owner supplies its own independently persisted currentValue.
        item.settingItemType = 5;
    }
    return item;
}

KSSettingItemCell *ks999_makeNativeSettingCell(KSSettingItem *item, NSString *reuseIdentifier) {
    if (!item || !ks999_nativeSettingsAvailable()) return nil;
    Class cellClass = NSClassFromString(@"KSSettingItemCell");
    KSSettingItemCell *cell = [[cellClass alloc] initWithStyle:UITableViewCellStyleDefault
                                             reuseIdentifier:reuseIdentifier];
    [cell updateUIWithItem:item];
    return cell;
}

KS999NativeSettingRow *ks999_makeNativeSettingRow(KSSettingItem *item,
                                                  NSString *identifier, BOOL interactive) {
    KSSettingItemCell *cell = ks999_makeNativeSettingCell(item, nil);
    if (!cell) return nil;
    KS999NativeSettingRow *row = [[KS999NativeSettingRow alloc]
        initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    row.nativeCell = cell;
    row.leftInset = row.rightInset = 19;
    row.backgroundColor = UIColor.clearColor;
    row.contentView.backgroundColor = UIColor.clearColor;
    row.selectionStyle = UITableViewCellSelectionStyleNone;
    row.accessibilityIdentifier = identifier;
    row.accessibilityLabel = item.title;
    cell.userInteractionEnabled = interactive;
    [row.contentView addSubview:cell];
    return row;
}
