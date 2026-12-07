#import "KS999SettingsEntry.h"
#import "KS999NativeFactory.h"
#import "KS999SettingsController.h"
#import <objc/runtime.h>
#import <math.h>

static char ks999_settingsStateKey;
static const CGFloat KS999HeaderBottomSpacing = 12;
static const CGFloat KS999HeadingSpacing = 8;

// A container for the same native card; never participates in table row indexing.
@interface KS999SettingsHeader : UIView
@property (nonatomic, weak) UIViewController *owner;
@property (nonatomic, weak) UITableView *table;
@property (nonatomic, strong) KS999NativeSettingRow *row;
@property (nonatomic, strong) UILabel *groupTitle;
@property (nonatomic) CGFloat rowHeight;
@end
@implementation KS999SettingsHeader
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.bounds);
    CGFloat left = self.row.leftInset + 16;
    CGFloat right = self.row.rightInset + 16;
    CGFloat titleHeight = ceil(self.groupTitle.font.lineHeight);
    self.groupTitle.frame = CGRectMake(left, 0, MAX(0, width - left - right), titleHeight);
    self.row.frame = CGRectMake(0, titleHeight + KS999HeadingSpacing, width, self.rowHeight);
}
- (BOOL)ks999_isCurrentHeader {
    return self.owner && self.window && self.table.tableHeaderView == self &&
        self.table.superview == self.owner.viewIfLoaded &&
        self.table.dataSource == (id)self.owner && self.table.delegate == (id)self.owner;
}
- (void)activate:(UITapGestureRecognizer *)tap {
    if ([self ks999_isCurrentHeader] && tap.state == UIGestureRecognizerStateRecognized &&
        CGRectContainsPoint(self.row.frame, [tap locationInView:self]))
        ks999_openSettings(self.owner);
}
- (BOOL)accessibilityActivate {
    if (![self ks999_isCurrentHeader]) return NO;
    ks999_openSettings(self.owner);
    return YES;
}
@end

@interface KS999SettingsState : NSObject
@property (nonatomic, weak) UITableView *table;
@property (nonatomic, strong) KSSettingItem *item;
@property (nonatomic, strong) KS999NativeSettingRow *row;
@property (nonatomic, strong) KS999SettingsHeader *header;
@property (nonatomic) BOOL updating;
@property (nonatomic) CGFloat leftInset;
@property (nonatomic) CGFloat rightInset;
@end
@implementation KS999SettingsState
@end

static UITableView *ks999_ownedTable(UIViewController *owner) {
    UITableView *result = nil;
    for (UIView *view in owner.viewIfLoaded.subviews) {
        if (![view isKindOfClass:UITableView.class]) continue;
        UITableView *table = (UITableView *)view;
        if (table.dataSource != (id)owner || table.delegate != (id)owner) continue;
        if (result) return nil; // Never guess between multiple native lists.
        result = table;
    }
    return result;
}

static void ks999_copyNativeCardStyle(KS999SettingsState *state) {
    BOOL geometryChanged = NO;
    BOOL contentChanged = NO;
    for (UITableViewCell *source in state.table.visibleCells) {
        if (![NSStringFromClass(source.class) isEqualToString:@"gifSettingModule.KSSettingHomeCardNormalCell"])
            continue;
        UIView *card = source.contentView.subviews.firstObject;
        if (!card) continue;
        CGFloat left = CGRectGetMinX(card.frame);
        CGFloat right = CGRectGetWidth(source.bounds) - CGRectGetMaxX(card.frame);
        if (!isfinite(left) || !isfinite(right) || left < 0 || right < 0 ||
            CGRectGetWidth(card.bounds) <= 0) continue;
        geometryChanged |= state.leftInset != left || state.rightInset != right;
        state.leftInset = left;
        state.rightInset = right;
        BOOL isGeneralSettings = NO;
        for (UIView *view in card.subviews) {
            if ([view isKindOfClass:UILabel.class] &&
                [((UILabel *)view).text isEqualToString:@"通用设置"]) isGeneralSettings = YES;
        }
        if (!isGeneralSettings) continue; // Never borrow a phone/account icon.
        for (UIView *view in card.subviews) {
            if (![view isKindOfClass:UIImageView.class]) continue;
            UIImageView *image = (UIImageView *)view;
            if (!image.image || image.hidden) continue;
            if (!state.item.image && [NSStringFromClass(image.class) isEqualToString:@"gifSettingModule.KSSettingHomeIconView"]) {
                state.item.image = image.image;
                contentChanged = YES;
            } else if (CGRectGetWidth(image.bounds) == 14 && state.item.indicatorImage != image.image) {
                state.item.indicatorImage = image.image;
                contentChanged = YES;
            }
        }
        break;
    }
    if (contentChanged) [state.row.nativeCell updateUIWithItem:state.item];
    if (geometryChanged) {
        state.row.leftInset = state.leftInset;
        state.row.rightInset = state.rightInset;
        [state.row setNeedsLayout];
        [state.header setNeedsLayout];
    }
}

void ks999_updateSettingsEntry(UIViewController *owner) {
    if (!NSThread.isMainThread) return;
    KS999SettingsState *state = objc_getAssociatedObject(owner, &ks999_settingsStateKey);
    if (state.updating) return;
    UITableView *table = ks999_ownedTable(owner);
    if (state && (!table || state.table != table)) {
        state.updating = YES;
        if (state.table.tableHeaderView == state.header) state.table.tableHeaderView = nil;
        state.header.owner = nil;
        objc_setAssociatedObject(owner, &ks999_settingsStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        state = nil;
    }
    if (!table) return;
    if (!state) {
        // A native/foreign header is not ours to replace or wrap.
        if (table.tableHeaderView || !ks999_nativeSettingsAvailable()) return;
        KSSettingItem *item = ks999_makeNativeSetting(@"KS999", @"com.ygxmm.ks999.settings", NO);
        if (!item) return;
        UIImage *entryIcon = [UIImage systemImageNamed:@"gearshape"];
        if (entryIcon) item.image = [entryIcon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        KS999NativeSettingRow *row = ks999_makeNativeSettingRow(item,
            @"com.ygxmm.ks999.settings-entry", NO);
        if (!row) return;
        state = [KS999SettingsState new];
        state.table = table;
        state.item = item;
        state.row = row;
        state.leftInset = row.leftInset;
        state.rightInset = row.rightInset;
        KS999SettingsHeader *header = [KS999SettingsHeader new];
        header.owner = owner;
        header.table = table;
        header.row = row;
        header.groupTitle = ks999_makeSettingsGroupTitle(@"插件");
        [header addSubview:header.groupTitle];
        header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        header.isAccessibilityElement = YES;
        header.accessibilityLabel = @"KS999";
        header.accessibilityIdentifier = @"com.ygxmm.ks999.settings-header";
        header.accessibilityTraits = UIAccessibilityTraitButton;
        row.accessibilityElementsHidden = YES;
        [header addSubview:row];
        [header addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:header
                                                                            action:@selector(activate:)]];
        state.header = header;
        objc_setAssociatedObject(owner, &ks999_settingsStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    state.updating = YES;
    @try {
        if (table.tableHeaderView && table.tableHeaderView != state.header) return;
        ks999_copyNativeCardStyle(state);
        Class cellClass = NSClassFromString(@"KSSettingItemCell");
        CGFloat rowHeight = [cellClass cellHeightWithItem:state.item];
        CGFloat width = CGRectGetWidth(table.bounds);
        if (!isfinite(rowHeight) || rowHeight <= 0 || !isfinite(width) || width <= 0) return;
        CGFloat height = rowHeight + ceil(state.header.groupTitle.font.lineHeight) +
            KS999HeadingSpacing + KS999HeaderBottomSpacing;
        BOOL heightChanged = CGRectGetHeight(state.header.frame) != height;
        CGRect frame = CGRectMake(0, 0, width, height);
        if (!CGRectEqualToRect(state.header.frame, frame) || state.header.rowHeight != rowHeight) {
            state.header.rowHeight = rowHeight;
            state.header.frame = frame;
            [state.header setNeedsLayout];
        }
        if (table.tableHeaderView != state.header || heightChanged) {
            // Only this assignment changes the table header; native rows are untouched.
            table.tableHeaderView = state.header;
        }
    } @finally {
        state.updating = NO;
    }
}
