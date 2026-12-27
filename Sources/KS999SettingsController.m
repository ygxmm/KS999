#import "KS999SettingsController.h"
#import "KS999AboutController.h"
#import "KS999PublishTimeSettingsController.h"
#import "KS999HomeChannelSettingsController.h"
#import "KS999BottomTabSettingsController.h"
#import "KS999NativeFactory.h"
#import "KS999Config.h"
#import "KS999BottomBar.h"
#import "KS999HotEntry.h"
#import "KS999CommercialPromotion.h"
#import <objc/message.h>
#import <math.h>
#import <objc/runtime.h>
#include <string.h>

NSString *const KS999DisplayName = @"视频全屏+底栏透明";
static NSString *const KS999AIAllRow = @"com.ygxmm.ks999.ai-filter-all-row";
static NSString *const KS999AIFeaturedRow = @"com.ygxmm.ks999.ai-filter-featured-row";
static NSString *const KS999LiveAllRow = @"com.ygxmm.ks999.live-filter-all-row";
static NSString *const KS999LiveFeaturedRow = @"com.ygxmm.ks999.live-filter-featured-row";
static NSString *const KS999BottomTabSettingsKey = @"com.ygxmm.ks999.bottom-tab-settings";

static UIImage *ks999_systemIcon(NSString *name) {
    UIImage *image = [UIImage systemImageNamed:name];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

static UIImage *ks999_splashAdIcon(void) {
    return ks999_systemIcon(@"nosign");
}

static BOOL ks999_validNativeSwitchCell(KSSettingItemCell *cell, KSSettingItem *item) {
    Class cellClass = NSClassFromString(@"KSSettingItemCell");
    Class itemClass = NSClassFromString(@"KSSettingItem");
    return cellClass && itemClass &&
        [cell isKindOfClass:cellClass] && [item isKindOfClass:itemClass] &&
        cell.baseSettingItem == item && [cell.rightSwitch isKindOfClass:UISwitch.class];
}

BOOL ks999_nativeSettingsAvailable(void) {
    Class item = NSClassFromString(@"KSSettingItem");
    Class cell = NSClassFromString(@"KSSettingItemCell");
    return item && cell &&
        class_getInstanceMethod(item, @selector(setUsesCardStyle:)) &&
        class_getInstanceMethod(item, @selector(setIndicatorImage:)) &&
        class_getInstanceMethod(item, @selector(setImage:)) &&
        class_getInstanceMethod(cell, @selector(updateUIWithItem:)) &&
        class_getInstanceMethod(cell, @selector(baseSettingItem)) &&
        class_getInstanceMethod(cell, @selector(rightSwitch)) &&
        class_getInstanceMethod(cell, @selector(setDelegate:)) &&
        class_getClassMethod(cell, @selector(cellHeightWithItem:));
}

// Validate the private selectors used by these rows before any typed dispatch.
static BOOL ks999_publishTimeMethodABI(Class cls, SEL selector, BOOL classMethod,
                                       char result, const char *arguments) {
    Method method = classMethod ? class_getClassMethod(cls, selector) : class_getInstanceMethod(cls, selector);
    if (!method) return NO;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (!signature || signature.numberOfArguments != strlen(arguments) + 2 ||
        signature.methodReturnType[0] != result) return NO;
    for (NSUInteger i = 0; i < strlen(arguments); i++)
        if ([signature getArgumentTypeAtIndex:i + 2][0] != arguments[i]) return NO;
    return YES;
}

static BOOL ks999_publishTimeNativeABI(void) {
    Class item = NSClassFromString(@"KSSettingItem");
    Class cell = NSClassFromString(@"KSSettingItemCell");
    if (![item isSubclassOfClass:NSObject.class] || ![cell isSubclassOfClass:UITableViewCell.class]) return NO;
    for (NSString *name in @[@"setTitle:", @"setSettingKey:", @"setCurrentValue:", @"setImage:", @"setIndicatorImage:"])
        if (!ks999_publishTimeMethodABI(item, NSSelectorFromString(name), NO, 'v', "@")) return NO;
    char booleanArguments[] = { @encode(BOOL)[0], 0 };
    for (NSString *name in @[@"setUsesCardStyle:", @"setFirstInCard:", @"setLastInCard:", @"setCardShowsSeparator:"])
        if (!ks999_publishTimeMethodABI(item, NSSelectorFromString(name), NO, 'v', booleanArguments)) return NO;
    return ks999_publishTimeMethodABI(item, @selector(setSettingItemType:), NO, 'v', @encode(long long)) &&
        ks999_publishTimeMethodABI(item, @selector(title), NO, '@', "") &&
        ks999_publishTimeMethodABI(item, @selector(settingKey), NO, '@', "") &&
        ks999_publishTimeMethodABI(cell, @selector(updateUIWithItem:), NO, 'v', "@") &&
        ks999_publishTimeMethodABI(cell, @selector(baseSettingItem), NO, '@', "") &&
        ks999_publishTimeMethodABI(cell, @selector(rightSwitch), NO, '@', "") &&
        ks999_publishTimeMethodABI(cell, @selector(setDelegate:), NO, 'v', "@") &&
        ks999_publishTimeMethodABI(cell, @selector(cellHeightWithItem:), YES, @encode(double)[0], "@");
}

// The custom page also verifies the callback delegate during every write.
BOOL ks999_nativeSettingRowABI(void) {
    return ks999_publishTimeNativeABI() &&
        ks999_publishTimeMethodABI(NSClassFromString(@"KSSettingItemCell"), @selector(delegate), NO, '@', "");
}

static NSString *ks999_featuredVideoLimitSummary(NSUInteger days) {
    return days == 0 ? @"关闭" : [NSString stringWithFormat:@"近 %lu 天", (unsigned long)days];
}

static NSString *ks999_featuredVideoLimitTitle(NSUInteger days) {
    return [NSString stringWithFormat:@"精选视频时限（%@）", ks999_featuredVideoLimitSummary(days)];
}

// Same native navigation row as About; this control is the sole activation owner.
@interface KS999PublishTimeRow : UIControl
@property (nonatomic, strong) KSSettingItemCell *nativeCell;
@property (nonatomic, strong) KSSettingItem *item;
@property (nonatomic, copy) BOOL (^activate)(void);
@end
@implementation KS999PublishTimeRow
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [self.nativeCell setHighlighted:highlighted animated:NO];
}
- (void)ks999_handleTap {
    [self accessibilityActivate];
}
- (BOOL)accessibilityActivate {
    return NSThread.isMainThread && self.enabled && self.window && self.activate && self.activate();
}
@end

// A separate activation owner: do not alter the existing time row.
@interface KS999HomeChannelRow : UIControl
@property (nonatomic, strong) KSSettingItemCell *nativeCell;
@property (nonatomic, strong) KSSettingItem *item;
@property (nonatomic, copy) BOOL (^activate)(void);
@end
@implementation KS999HomeChannelRow
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [self.nativeCell setHighlighted:highlighted animated:NO];
}
- (void)ks999_handleTap {
    [self accessibilityActivate];
}
- (BOOL)accessibilityActivate {
    return NSThread.isMainThread && self.enabled && self.window && self.activate && self.activate();
}
@end

@interface KS999ScopePair : NSObject
@property (nonatomic, strong) KSSettingItemCell *allCell;
@property (nonatomic, strong) KSSettingItemCell *featuredCell;
@property (nonatomic, strong) KSSettingItem *allItem;
@property (nonatomic, strong) KSSettingItem *featuredItem;
@end
@implementation KS999ScopePair
@end

// 设置页的背景覆盖导航区，开关沿用快手的原生控件。
@interface KS999SettingsController : UIViewController
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) KSSettingItemCell *splashCell;
@property (nonatomic, strong) KSSettingItemCell *bottomBarCell;
@property (nonatomic, strong) KSSettingItemCell *featuredAdFilterCell;
@property (nonatomic, strong) KS999ScopePair *livePair;
@property (nonatomic, strong) KS999ScopePair *aiPair;
@property (nonatomic, strong) KSSettingItemCell *captionCleanupCell;
@property (nonatomic, strong) KSSettingItem *captionCleanupItem;
@property (nonatomic, strong) KSSettingItemCell *commentInputHiddenCell;
@property (nonatomic, strong) KSSettingItemCell *hotEntryHiddenCell;
@property (nonatomic, strong) KS999PublishTimeRow *publishTimeRow;
@property (nonatomic, strong) KS999HomeChannelRow *homeChannelRow;
@property (nonatomic, strong) KS999HomeChannelRow *bottomTabRow;
@property (nonatomic, strong) KS999HomeChannelRow *featuredVideoLimitRow;
@property (nonatomic, weak) UIAlertController *featuredVideoLimitAlert;
@property (nonatomic, weak) UIAlertAction *featuredVideoLimitSaveAction;
@property (nonatomic, weak) UITextField *featuredVideoLimitTextField;
@property (nonatomic, strong) KSSettingItemCell *adFloatCell;
@property (nonatomic, strong) KSSettingItemCell *commercialPromotionCell;
@property (nonatomic, strong) KSSettingItem *commercialPromotionItem;
@property (nonatomic) CGFloat commercialPromotionHeight;
@property (nonatomic, strong) KSSettingItemCell *shareSaveCell;
@property (nonatomic, strong) KSSettingItem *shareSaveItem;
@property (nonatomic) CGFloat shareSaveHeight;
@property (nonatomic, strong) KSSettingItemCell *startupMuteCell;
@property (nonatomic, strong) KSSettingItem *startupMuteItem;
@property (nonatomic, strong) KSSettingItemCell *autoScrollNextCell;
@property (nonatomic, strong) KSSettingItem *autoScrollNextItem;
@property (nonatomic) CGFloat adFloatHeight;
@property (nonatomic) CGFloat startupMuteHeight;
@property (nonatomic) CGFloat autoScrollNextHeight;
@property (nonatomic) CGFloat splashHeight;
@property (nonatomic) CGFloat bottomBarHeight;
@property (nonatomic) CGFloat featuredAdFilterHeight;
@property (nonatomic) CGFloat commentInputHiddenHeight;
@property (nonatomic) CGFloat hotEntryHiddenHeight;
@property (nonatomic, strong) UIColor *nativeBackground;
@property (nonatomic, weak) UINavigationController *managedNavigation;
@property (nonatomic) BOOL previousNavigationHidden;
@property (nonatomic) BOOL navigationTaken;
- (BOOL)ks999_openAboutSection:(KS999AboutSection)section;
- (BOOL)ks999_openPublishTimePage:(KS999PublishTimeRow *)sender;
- (BOOL)ks999_openHomeChannelPage:(KS999HomeChannelRow *)sender;
- (BOOL)ks999_openBottomTabPage:(KS999HomeChannelRow *)sender;
- (BOOL)ks999_openFeaturedVideoLimitEditor:(KS999HomeChannelRow *)sender;
- (BOOL)ks999_isCurrentFeaturedVideoLimitRow:(KS999HomeChannelRow *)sender;
- (void)ks999_featuredVideoLimitInputChanged:(UITextField *)sender;
- (void)ks999_refreshFeaturedVideoLimitRow:(KS999HomeChannelRow *)row;
- (void)ks999_showFeaturedVideoLimitSaveFailureForRow:(KS999HomeChannelRow *)row afterAlert:(UIAlertController *)alert;
@end

@implementation KS999SettingsController
- (void)ks999_applyPageAppearance {
    UIColor *background = self.nativeBackground;
    UIColor *resolved = [background resolvedColorWithTraitCollection:self.traitCollection];
    if (!resolved || CGColorGetAlpha(resolved.CGColor) < 1) background = UIColor.systemGroupedBackgroundColor;
    self.view.backgroundColor = background;
    self.view.opaque = YES;
    self.scrollView.backgroundColor = background;
    self.scrollView.opaque = YES;
    // These appearances belong to this navigation item, not to the shared bar.
    UINavigationBarAppearance *appearance = [self.navigationController.navigationBar.standardAppearance copy];
    if (!appearance) appearance = [UINavigationBarAppearance new];
    [appearance configureWithOpaqueBackground];
    appearance.backgroundColor = background;
    appearance.shadowColor = UIColor.clearColor;
    self.navigationItem.standardAppearance = appearance;
    self.navigationItem.scrollEdgeAppearance = appearance;
    self.navigationItem.compactAppearance = appearance;
    SEL compactScrollEdge = NSSelectorFromString(@"setCompactScrollEdgeAppearance:");
    if ([self.navigationItem respondsToSelector:compactScrollEdge]) {
        ((void (*)(id, SEL, UINavigationBarAppearance *))objc_msgSend)(
            self.navigationItem, compactScrollEdge, appearance);
    }
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.edgesForExtendedLayout = UIRectEdgeAll;
    self.extendedLayoutIncludesOpaqueBars = YES;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    UIScrollView *scroll = [UIScrollView new];
    self.scrollView = scroll;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:scroll];

    UILabel *title = ks999_makeSettingsGroupTitle(@"通用");
    UIView *heading = [UIView new];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [heading addSubview:title];
    self.splashCell.translatesAutoresizingMaskIntoConstraints = NO;
    self.bottomBarCell.translatesAutoresizingMaskIntoConstraints = NO;
    self.featuredAdFilterCell.translatesAutoresizingMaskIntoConstraints = NO;
    self.commentInputHiddenCell.translatesAutoresizingMaskIntoConstraints = NO;
    self.hotEntryHiddenCell.translatesAutoresizingMaskIntoConstraints = NO;
    NSMutableArray<UIView *> *rows = [NSMutableArray arrayWithArray:@[
        heading, self.splashCell, self.bottomBarCell, self.featuredAdFilterCell, self.commentInputHiddenCell, self.hotEntryHiddenCell
    ]];
    // The optional navigation row never inserts a nil view into the legacy card.
    if (self.publishTimeRow) {
        self.publishTimeRow.translatesAutoresizingMaskIntoConstraints = NO;
        [rows addObject:self.publishTimeRow];
    }
    NSUInteger anchor = [rows indexOfObjectIdenticalTo:self.featuredAdFilterCell];
    if (anchor != NSNotFound) {
        if (self.livePair) {
            [rows insertObject:self.livePair.allCell atIndex:++anchor];
            [rows insertObject:self.livePair.featuredCell atIndex:++anchor];
        }
        if (self.aiPair) {
            [rows insertObject:self.aiPair.allCell atIndex:++anchor];
            [rows insertObject:self.aiPair.featuredCell atIndex:++anchor];
        }
        if (self.captionCleanupCell)
            [rows insertObject:self.captionCleanupCell atIndex:++anchor];
    }
    UIStackView *group = [[UIStackView alloc] initWithArrangedSubviews:rows];
    group.axis = UILayoutConstraintAxisVertical;
    // A separate optional card leaves the original five switches and time link intact.
    if (self.adFloatCell && isfinite(self.adFloatHeight) && self.adFloatHeight > 0) {
        UIView *adSpacing = [UIView new];
        [adSpacing.heightAnchor constraintEqualToConstant:16].active = YES;
        UILabel *adTitle = ks999_makeSettingsGroupTitle(@"广告浮窗");
        UIStackView *adHeading = [[UIStackView alloc] initWithArrangedSubviews:@[adTitle]];
        adHeading.layoutMarginsRelativeArrangement = YES;
        adHeading.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, 16, 8, 16);
        self.adFloatCell.translatesAutoresizingMaskIntoConstraints = NO;
        [self.adFloatCell.heightAnchor constraintEqualToConstant:self.adFloatHeight].active = YES;
        UIStackView *adGroup = [[UIStackView alloc] initWithArrangedSubviews:@[adHeading, self.adFloatCell]];
        adGroup.axis = UILayoutConstraintAxisVertical;
        [group addArrangedSubview:adSpacing];
        [group addArrangedSubview:adGroup];
    }
    // Promotion-bar hiding is a separate native card beside the ad-float setting.
    if (self.commercialPromotionCell && isfinite(self.commercialPromotionHeight) && self.commercialPromotionHeight > 0) {
        UIView *promotionSpacing = [UIView new];
        [promotionSpacing.heightAnchor constraintEqualToConstant:16].active = YES;
        UILabel *promotionTitle = ks999_makeSettingsGroupTitle(@"商业推广");
        UIStackView *promotionHeading = [[UIStackView alloc] initWithArrangedSubviews:@[promotionTitle]];
        promotionHeading.layoutMarginsRelativeArrangement = YES;
        promotionHeading.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, 16, 8, 16);
        self.commercialPromotionCell.translatesAutoresizingMaskIntoConstraints = NO;
        [self.commercialPromotionCell.heightAnchor constraintEqualToConstant:self.commercialPromotionHeight].active = YES;
        UIStackView *promotionGroup = [[UIStackView alloc]
            initWithArrangedSubviews:@[promotionHeading, self.commercialPromotionCell]];
        promotionGroup.axis = UILayoutConstraintAxisVertical;
        [group addArrangedSubview:promotionSpacing];
        [group addArrangedSubview:promotionGroup];
    }
    // Keep startup mute in its own native card; the legacy card and its styles stay unchanged.
    if (self.startupMuteCell && isfinite(self.startupMuteHeight) && self.startupMuteHeight > 0) {
        UIView *startupMuteSpacing = [UIView new];
        [startupMuteSpacing.heightAnchor constraintEqualToConstant:16].active = YES;
        UILabel *startupMuteTitle = ks999_makeSettingsGroupTitle(@"启动静音");
        UIStackView *startupMuteHeading = [[UIStackView alloc] initWithArrangedSubviews:@[startupMuteTitle]];
        startupMuteHeading.layoutMarginsRelativeArrangement = YES;
        startupMuteHeading.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, 16, 8, 16);
        self.startupMuteCell.translatesAutoresizingMaskIntoConstraints = NO;
        [self.startupMuteCell.heightAnchor constraintEqualToConstant:self.startupMuteHeight].active = YES;
        UIStackView *startupMuteGroup = [[UIStackView alloc]
            initWithArrangedSubviews:@[startupMuteHeading, self.startupMuteCell]];
        startupMuteGroup.axis = UILayoutConstraintAxisVertical;
        [group addArrangedSubview:startupMuteSpacing];
        [group addArrangedSubview:startupMuteGroup];
    }
    // Auto-next gets an independent optional card; absence cannot affect legacy settings.
    if (self.autoScrollNextCell && isfinite(self.autoScrollNextHeight) && self.autoScrollNextHeight > 0) {
        UIView *autoScrollNextSpacing = [UIView new];
        [autoScrollNextSpacing.heightAnchor constraintEqualToConstant:16].active = YES;
        UILabel *autoScrollNextTitle = ks999_makeSettingsGroupTitle(@"自动滑动");
        UIStackView *autoScrollNextHeading = [[UIStackView alloc] initWithArrangedSubviews:@[autoScrollNextTitle]];
        autoScrollNextHeading.layoutMarginsRelativeArrangement = YES;
        autoScrollNextHeading.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, 16, 8, 16);
        self.autoScrollNextCell.translatesAutoresizingMaskIntoConstraints = NO;
        [self.autoScrollNextCell.heightAnchor constraintEqualToConstant:self.autoScrollNextHeight].active = YES;
        UIStackView *autoScrollNextGroup = [[UIStackView alloc]
            initWithArrangedSubviews:@[autoScrollNextHeading, self.autoScrollNextCell]];
        autoScrollNextGroup.axis = UILayoutConstraintAxisVertical;
        [group addArrangedSubview:autoScrollNextSpacing];
        [group addArrangedSubview:autoScrollNextGroup];
    }
    // Share-save is an independent native card; enabling it never starts a download.
    if (self.shareSaveCell && isfinite(self.shareSaveHeight) && self.shareSaveHeight > 0) {
        UIView *shareSaveSpacing = [UIView new];
        [shareSaveSpacing.heightAnchor constraintEqualToConstant:16].active = YES;
        UILabel *shareSaveTitle = ks999_makeSettingsGroupTitle(@"作品下载");
        UIStackView *shareSaveHeading = [[UIStackView alloc] initWithArrangedSubviews:@[shareSaveTitle]];
        shareSaveHeading.layoutMarginsRelativeArrangement = YES;
        shareSaveHeading.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, 16, 8, 16);
        self.shareSaveCell.translatesAutoresizingMaskIntoConstraints = NO;
        [self.shareSaveCell.heightAnchor constraintEqualToConstant:self.shareSaveHeight].active = YES;
        UIStackView *shareSaveGroup = [[UIStackView alloc]
            initWithArrangedSubviews:@[shareSaveHeading, self.shareSaveCell]];
        shareSaveGroup.axis = UILayoutConstraintAxisVertical;
        [group addArrangedSubview:shareSaveSpacing];
        [group addArrangedSubview:shareSaveGroup];
    }
    // Independent navigation card: no switch and no change to existing tails.
    if (self.homeChannelRow) {
        UIView *homeSpacing = [UIView new];
        [homeSpacing.heightAnchor constraintEqualToConstant:16].active = YES;
        self.homeChannelRow.translatesAutoresizingMaskIntoConstraints = NO;
        [group addArrangedSubview:homeSpacing];
        [group addArrangedSubview:self.homeChannelRow];
    }
    if (self.bottomTabRow) {
        UIView *bottomTabSpacing = [UIView new];
        [bottomTabSpacing.heightAnchor constraintEqualToConstant:16].active = YES;
        self.bottomTabRow.translatesAutoresizingMaskIntoConstraints = NO;
        [group addArrangedSubview:bottomTabSpacing];
        [group addArrangedSubview:self.bottomTabRow];
    }
    // Its own optional card sits after the navigation cards and before About.
    if (self.featuredVideoLimitRow) {
        UIView *featuredLimitSpacing = [UIView new];
        [featuredLimitSpacing.heightAnchor constraintEqualToConstant:16].active = YES;
        self.featuredVideoLimitRow.translatesAutoresizingMaskIntoConstraints = NO;
        [group addArrangedSubview:featuredLimitSpacing];
        [group addArrangedSubview:self.featuredVideoLimitRow];
    }
    __weak typeof(self) weakSelf = self;
    UIStackView *about = ks999_makeAboutGroup(^BOOL(KS999AboutSection section) {
        return [weakSelf ks999_openAboutSection:section];
    });
    if (about) {
        UIView *spacing = [UIView new];
        [spacing.heightAnchor constraintEqualToConstant:16].active = YES;
        [group addArrangedSubview:spacing];
        [group addArrangedSubview:about];
    }
    group.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:group];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    UILayoutGuide *content = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [group.topAnchor constraintEqualToAnchor:content.topAnchor constant:12],
        [group.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-12],
        [group.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:19],
        [group.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-19],
        [group.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-38],
        [title.leadingAnchor constraintEqualToAnchor:heading.leadingAnchor constant:16],
        [title.trailingAnchor constraintEqualToAnchor:heading.trailingAnchor constant:-16],
        [title.topAnchor constraintEqualToAnchor:heading.topAnchor constant:8],
        [title.bottomAnchor constraintEqualToAnchor:heading.bottomAnchor constant:-8],
        [self.splashCell.heightAnchor constraintEqualToConstant:self.splashHeight],
        [self.bottomBarCell.heightAnchor constraintEqualToConstant:self.bottomBarHeight],
        [self.featuredAdFilterCell.heightAnchor constraintEqualToConstant:self.featuredAdFilterHeight],
        [self.commentInputHiddenCell.heightAnchor constraintEqualToConstant:self.commentInputHiddenHeight],
        [self.hotEntryHiddenCell.heightAnchor constraintEqualToConstant:self.hotEntryHiddenHeight]
    ]];
    [self ks999_applyPageAppearance];
}
- (BOOL)ks999_openPublishTimePage:(KS999PublishTimeRow *)sender {
    if (!NSThread.isMainThread || sender != self.publishTimeRow || !sender.enabled ||
        !sender.window || sender.window != self.viewIfLoaded.window ||
        sender.nativeCell.baseSettingItem != sender.item ||
        ![sender.item.settingKey isEqualToString:@"com.ygxmm.ks999.publish-time-settings"]) return NO;
    return ks999_openPublishTimeSettings(self, self.nativeBackground, self.previousNavigationHidden);
}
- (BOOL)ks999_openHomeChannelPage:(KS999HomeChannelRow *)sender {
    if (!NSThread.isMainThread || sender != self.homeChannelRow || !sender.enabled ||
        !sender.window || sender.window != self.viewIfLoaded.window ||
        ![sender isDescendantOfView:self.scrollView] || !ks999_publishTimeNativeABI()) return NO;
    @try {
        if (sender.nativeCell.baseSettingItem != sender.item ||
            ![sender.item.settingKey isEqualToString:@"com.ygxmm.ks999.home-channel-settings"]) return NO;
        return ks999_openHomeChannelSettings(self, self.nativeBackground, self.previousNavigationHidden);
    } @catch (__unused NSException *exception) {
        return NO;
    }
}
- (BOOL)ks999_openBottomTabPage:(KS999HomeChannelRow *)sender {
    if (!NSThread.isMainThread || !sender || sender != self.bottomTabRow || !sender.enabled ||
        !sender.window || sender.window != self.viewIfLoaded.window ||
        ![sender isDescendantOfView:self.scrollView] || !ks999_publishTimeNativeABI()) return NO;
    @try {
        if (sender.nativeCell.superview != sender || sender.nativeCell.baseSettingItem != sender.item ||
            ![sender.item.settingKey isEqualToString:KS999BottomTabSettingsKey]) return NO;
        return ks999_openBottomTabSettings(self, self.nativeBackground, self.previousNavigationHidden);
    } @catch (__unused NSException *exception) {
        return NO;
    }
}
- (BOOL)ks999_openFeaturedVideoLimitEditor:(KS999HomeChannelRow *)sender {
    UINavigationController *navigation = self.navigationController;
    if (![self ks999_isCurrentFeaturedVideoLimitRow:sender] || navigation.transitionCoordinator ||
        self.presentedViewController || self.isBeingDismissed || self.isMovingFromParentViewController) return NO;

    NSUInteger currentDays = ks999_featuredVideoDays();
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"精选视频时限"
        message:@"按视频发布时间限制精选内容。单位：天，输入 0 关闭；保存后精选生效。上限 2147483647 天。"
        preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakPage = self;
    __weak KS999HomeChannelRow *weakRow = sender;
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.keyboardType = UIKeyboardTypeNumberPad;
        field.text = [NSString stringWithFormat:@"%lu", (unsigned long)currentDays];
        field.accessibilityLabel = @"精选视频时限，单位天";
        field.accessibilityHint = @"输入纯整数天数，0 关闭。";
    }];
    UITextField *field = alert.textFields.firstObject;
    if (!field) return NO;
    [field addTarget:self action:@selector(ks999_featuredVideoLimitInputChanged:)
        forControlEvents:UIControlEventEditingChanged];
    UIAlertAction *cancel = [UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil];
    __weak UIAlertController *weakAlert = alert;
    __weak UITextField *weakField = field;
    UIAlertAction *save = [UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) {
            KS999SettingsController *page = weakPage;
            KS999HomeChannelRow *row = weakRow;
            UITextField *input = weakField;
            if (!page || !input || ![page ks999_isCurrentFeaturedVideoLimitRow:row]) return;
            NSUInteger days = 0;
            if (!ks999_parseFeaturedVideoDays(input.text ?: @"", &days)) {
                [page ks999_featuredVideoLimitInputChanged:input];
                return;
            }
            if (!ks999_setFeaturedVideoDays(days)) {
                [page ks999_showFeaturedVideoLimitSaveFailureForRow:row afterAlert:weakAlert];
                return;
            }
            [page ks999_refreshFeaturedVideoLimitRow:row];
        }];
    NSUInteger parsedDays = 0;
    save.enabled = ks999_parseFeaturedVideoDays(field.text ?: @"", &parsedDays);
    [alert addAction:cancel];
    [alert addAction:save];
    alert.preferredAction = save;
    self.featuredVideoLimitAlert = alert;
    self.featuredVideoLimitSaveAction = save;
    self.featuredVideoLimitTextField = field;
    [self presentViewController:alert animated:YES completion:nil];
    return YES;
}
- (BOOL)ks999_isCurrentFeaturedVideoLimitRow:(KS999HomeChannelRow *)sender {
    if (!NSThread.isMainThread || sender != self.featuredVideoLimitRow || !sender.enabled ||
        !sender.window || sender.window != self.viewIfLoaded.window ||
        ![sender isDescendantOfView:self.scrollView] || !sender.nativeCell || !sender.item ||
        sender.nativeCell.baseSettingItem != sender.item ||
        ![sender.item.settingKey isEqualToString:KS999FeaturedVideoDaysKey]) return NO;
    UINavigationController *navigation = self.navigationController;
    return navigation && navigation.topViewController == self && !self.isBeingDismissed &&
        !self.isMovingFromParentViewController;
}
- (void)ks999_featuredVideoLimitInputChanged:(UITextField *)sender {
    if (!NSThread.isMainThread || sender != self.featuredVideoLimitTextField ||
        ![self ks999_isCurrentFeaturedVideoLimitRow:self.featuredVideoLimitRow] ||
        self.presentedViewController != self.featuredVideoLimitAlert || !self.featuredVideoLimitSaveAction) return;
    NSUInteger days = 0;
    BOOL valid = ks999_parseFeaturedVideoDays(sender.text ?: @"", &days);
    self.featuredVideoLimitSaveAction.enabled = valid;
    self.featuredVideoLimitAlert.message = valid
        ? @"按视频发布时间限制精选内容。单位：天，输入 0 关闭；保存后精选生效。上限 2147483647 天。"
        : @"请输入不超过 2147483647 的纯整数天数；0 关闭。";
}
- (void)ks999_refreshFeaturedVideoLimitRow:(KS999HomeChannelRow *)row {
    if (![self ks999_isCurrentFeaturedVideoLimitRow:row]) return;
    NSUInteger days = ks999_featuredVideoDays();
    row.item.title = ks999_featuredVideoLimitTitle(days);
    row.item.currentValue = @(days);
    [row.nativeCell updateUIWithItem:row.item];
    row.accessibilityLabel = row.item.title;
    row.accessibilityValue = ks999_featuredVideoLimitSummary(days);
    row.accessibilityHint = @"按视频发布时间限制精选内容；0 关闭。保存后精选生效。";
}
- (void)ks999_showFeaturedVideoLimitSaveFailureForRow:(KS999HomeChannelRow *)row
                                              afterAlert:(UIAlertController *)alert {
    __weak typeof(self) weakPage = self;
    __weak KS999HomeChannelRow *weakRow = row;
    dispatch_async(dispatch_get_main_queue(), ^{
        KS999SettingsController *page = weakPage;
        KS999HomeChannelRow *currentRow = weakRow;
        if (!page || ![page ks999_isCurrentFeaturedVideoLimitRow:currentRow]) return;
        void (^showFailure)(void) = ^{
            KS999SettingsController *strongPage = weakPage;
            KS999HomeChannelRow *strongRow = weakRow;
            UINavigationController *navigation = strongPage.navigationController;
            if (!strongPage || ![strongPage ks999_isCurrentFeaturedVideoLimitRow:strongRow] ||
                strongPage.presentedViewController || navigation.transitionCoordinator) return;
            UIAlertController *failure = [UIAlertController alertControllerWithTitle:@"保存失败"
                message:@"精选视频时限未能保存，当前设置未更新。请稍后重试。"
                preferredStyle:UIAlertControllerStyleAlert];
            [failure addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
            [strongPage presentViewController:failure animated:YES completion:nil];
        };
        if (page.presentedViewController == alert) {
            [page dismissViewControllerAnimated:NO completion:showFailure];
        } else if (!page.presentedViewController) {
            showFailure();
        }
    });
}
- (BOOL)ks999_openAboutSection:(KS999AboutSection)section {
    UINavigationController *navigation = self.navigationController;
    if (!NSThread.isMainThread || !self.viewIfLoaded.window ||
        navigation.topViewController != self || navigation.transitionCoordinator ||
        self.presentedViewController || self.isBeingDismissed || self.isMovingFromParentViewController ||
        section > KS999AboutSectionLicense) return NO;
    KS999AboutController *page = [[KS999AboutController alloc] initWithSection:section];
    page.nativeBackground = self.nativeBackground;
    page.navigationOwner = self;
    page.managedNavigation = navigation;
    page.previousNavigationHidden = self.previousNavigationHidden;
    [navigation pushViewController:page animated:YES];
    return YES;
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (self.isViewLoaded && [self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection])
        [self ks999_applyPageAppearance];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (!self.navigationTaken) {
        self.managedNavigation = self.navigationController;
        self.previousNavigationHidden = self.navigationController.navigationBarHidden;
        self.navigationTaken = YES;
    }
    [self ks999_applyPageAppearance];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    // UIKit calls appearance again when an interactive pop is cancelled.
    // Keep the original capture until disappearance actually completes.
    if (self.navigationTaken && self.navigationController == self.managedNavigation &&
        self.navigationController.topViewController == self && self.view.window) {
        [self.navigationController setNavigationBarHidden:NO animated:NO];
    }
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (!self.navigationTaken || self.navigationController != self.managedNavigation) return;
    UINavigationController *navigation = self.managedNavigation;
    // 关于详情仍属于插件设置栈，暂不归还进入插件前的导航栏显隐状态。
    if (([navigation.topViewController isKindOfClass:KS999AboutController.class] ||
         [navigation.topViewController isKindOfClass:KS999PublishTimeSettingsController.class] ||
         [navigation.topViewController isKindOfClass:KS999HomeChannelSettingsController.class] ||
         [navigation.topViewController isKindOfClass:KS999BottomTabSettingsController.class]) &&
        [navigation.viewControllers containsObject:self]) return;
    BOOL previousHidden = self.previousNavigationHidden;
    id<UIViewControllerTransitionCoordinator> transition = self.transitionCoordinator;
    __weak typeof(self) weakSelf = self;
    if (transition && [transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            KS999SettingsController *strongSelf = weakSelf;
            if (!strongSelf || strongSelf.managedNavigation != navigation || !strongSelf.navigationTaken) return;
            if (context.isCancelled) {
                if (navigation.topViewController == strongSelf && strongSelf.view.window)
                    [navigation setNavigationBarHidden:NO animated:NO];
                return; // Keep the original snapshot for a later, completed pop.
            }
            [navigation setNavigationBarHidden:previousHidden animated:NO];
            strongSelf.navigationTaken = NO;
            strongSelf.managedNavigation = nil;
        }]) return;
    [navigation setNavigationBarHidden:previousHidden animated:animated];
    self.navigationTaken = NO;
    self.managedNavigation = nil;
}
- (void)ks999_toggleScope:(KS999ScopePair *)pair cell:(KSSettingItemCell *)cell enabled:(BOOL)enabled {
    if (!pair || (pair != self.aiPair && pair != self.livePair)) return;
    BOOL ai = pair == self.aiPair;
    if (cell != pair.allCell && cell != pair.featuredCell) return;
    KS999FilterScope option = cell == pair.allCell ? KS999FilterAll : KS999FilterFeatured;
    if (!ks999_validNativeSwitchCell(pair.allCell, pair.allItem) ||
        !ks999_validNativeSwitchCell(pair.featuredCell, pair.featuredItem) ||
        ![pair.allItem.settingKey isEqualToString:(ai ? KS999AIAllRow : KS999LiveAllRow)] ||
        ![pair.featuredItem.settingKey isEqualToString:(ai ? KS999AIFeaturedRow : KS999LiveFeaturedRow)] ||
        pair.allCell.delegate != self || pair.featuredCell.delegate != self) return;
    KS999FilterScope current = ai ? ks999_aiFilterMode() : ks999_liveFilterMode();
    KS999FilterScope next = ks999_filterAfterToggle(current, option, enabled);
    BOOL saved = ai ? ks999_setAIFilterMode(next) : ks999_setLiveFilterMode(next);
    if (!saved) next = ai ? ks999_aiFilterMode() : ks999_liveFilterMode();
    BOOL all = next == KS999FilterAll;
    BOOL featured = next == KS999FilterFeatured;
    pair.allItem.currentValue = @(all);
    pair.featuredItem.currentValue = @(featured);
    [pair.allCell.rightSwitch setOn:all animated:NO];
    [pair.featuredCell.rightSwitch setOn:featured animated:NO];
}
- (void)settingItemCell:(KSSettingItemCell *)cell didChangeSwitcher:(UISwitch *)sender {
    if (!NSThread.isMainThread || !cell ||
        ![cell isKindOfClass:NSClassFromString(@"KSSettingItemCell")] ||
        ![sender isKindOfClass:UISwitch.class]) return;
    if (cell != self.splashCell && cell != self.bottomBarCell &&
        cell != self.featuredAdFilterCell && cell != self.commentInputHiddenCell &&
        cell != self.livePair.allCell && cell != self.livePair.featuredCell &&
        cell != self.aiPair.allCell && cell != self.aiPair.featuredCell &&
        cell != self.captionCleanupCell &&
        cell != self.hotEntryHiddenCell && cell != self.adFloatCell &&
        cell != self.commercialPromotionCell &&
        cell != self.shareSaveCell &&
        cell != self.startupMuteCell && cell != self.autoScrollNextCell) return;
    KSSettingItem *item = cell.baseSettingItem;
    if (!ks999_validNativeSwitchCell(cell, item) || sender != cell.rightSwitch ||
        ![item.settingKey isKindOfClass:NSString.class]) return;
    if (cell == self.splashCell && [item.settingKey isEqualToString:KS999SplashAdRemovalKey]) {
        item.currentValue = @(sender.isOn);
        ks999_setSplashAdRemovalEnabled(sender.isOn);
    } else if (cell == self.bottomBarCell && [item.settingKey isEqualToString:KS999BottomBarTransparentKey]) {
        item.currentValue = @(sender.isOn);
        ks999_setBottomBarTransparentEnabled(sender.isOn);
        ks999_refreshCubeBottomBars();
    } else if (cell == self.featuredAdFilterCell && sender == self.featuredAdFilterCell.rightSwitch &&
               [item.settingKey isEqualToString:KS999FeaturedAdFilterKey]) {
        item.currentValue = @(sender.isOn);
        ks999_setFeaturedAdFilterEnabled(sender.isOn);
    } else if (cell == self.livePair.allCell || cell == self.livePair.featuredCell) {
        [self ks999_toggleScope:self.livePair cell:cell enabled:sender.isOn];
    } else if (cell == self.aiPair.allCell || cell == self.aiPair.featuredCell) {
        [self ks999_toggleScope:self.aiPair cell:cell enabled:sender.isOn];
    } else if (cell == self.captionCleanupCell && sender == self.captionCleanupCell.rightSwitch &&
               item == self.captionCleanupItem && cell.delegate == self &&
               [item.settingKey isEqualToString:KS999CaptionCleanupKey]) {
        item.currentValue = @(sender.isOn);
        ks999_setCaptionCleanupEnabled(sender.isOn);
    } else if (cell == self.commentInputHiddenCell && sender == self.commentInputHiddenCell.rightSwitch &&
               [item.settingKey isEqualToString:KS999CommentInputHiddenKey]) {
        item.currentValue = @(sender.isOn);
        ks999_setCommentInputHiddenEnabled(sender.isOn);
        ks999_refreshCubeBottomBars();
    } else if (cell == self.hotEntryHiddenCell && sender == self.hotEntryHiddenCell.rightSwitch &&
               [item.settingKey isEqualToString:KS999HotEntryHiddenKey]) {
        item.currentValue = @(sender.isOn);
        ks999_setHotEntryHiddenEnabled(sender.isOn);
        ks999_refreshHotEntryGroups();
    } else if (cell == self.adFloatCell && sender == self.adFloatCell.rightSwitch &&
               [item.settingKey isEqualToString:KS999AdFloatHiddenKey]) {
        item.currentValue = @(sender.isOn);
        ks999_setAdFloatHiddenEnabled(sender.isOn);
    } else if (cell == self.commercialPromotionCell && sender == self.commercialPromotionCell.rightSwitch &&
               item == self.commercialPromotionItem &&
               [item.settingKey isEqualToString:KS999CommercialPromotionHiddenKey]) {
        item.currentValue = @(sender.isOn);
        ks999_setCommercialPromotionHiddenEnabled(sender.isOn);
        ks999_refreshCommercialPromotions();
    } else if (cell == self.shareSaveCell && sender == self.shareSaveCell.rightSwitch &&
               item == self.shareSaveItem &&
               [item.settingKey isEqualToString:KS999ShareSaveEnabledKey]) {
        item.currentValue = @(sender.isOn);
        ks999_setShareSaveEnabled(sender.isOn);
    } else if (cell == self.startupMuteCell && sender == self.startupMuteCell.rightSwitch &&
               item == self.startupMuteItem &&
               [item.settingKey isEqualToString:KS999StartupMuteEnabledKey]) {
        item.currentValue = @(sender.isOn);
        ks999_setStartupMuteEnabled(sender.isOn);
    } else if (cell == self.autoScrollNextCell && sender == self.autoScrollNextCell.rightSwitch &&
               item == self.autoScrollNextItem &&
               [item.settingKey isEqualToString:KS999AutoScrollNextEnabledKey]) {
        item.currentValue = @(sender.isOn);
        ks999_setAutoScrollNextEnabled(sender.isOn);
    }
}
@end

static KSSettingItemCell *ks999_makeScopeRow(NSString *title, NSString *key, NSString *icon,
                                          NSString *hint, BOOL selected) {
    KSSettingItem *item = ks999_makeNativeSetting(title, key, YES);
    if (![item isKindOfClass:NSClassFromString(@"KSSettingItem")] || ![item.settingKey isEqualToString:key]) return nil;
    item.image = ks999_systemIcon(icon);
    item.currentValue = @(selected);
    item.firstInCard = NO;
    item.lastInCard = NO;
    item.cardShowsSeparator = YES;
    KSSettingItemCell *cell = ks999_makeNativeSettingCell(item, nil);
    if (!ks999_validNativeSwitchCell(cell, item)) return nil;
    CGFloat height = [cell.class cellHeightWithItem:item];
    if (!isfinite(height) || height <= 0) return nil;
    cell.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.heightAnchor constraintEqualToConstant:height].active = YES;
    cell.accessibilityIdentifier = key;
    cell.rightSwitch.accessibilityIdentifier = [key stringByAppendingString:@"-switch"];
    cell.rightSwitch.accessibilityLabel = title;
    cell.rightSwitch.accessibilityHint = hint;
    return cell;
}

static KS999ScopePair *ks999_makeScopePair(KS999SettingsController *page, BOOL ai) {
    if (!NSThread.isMainThread || !page || !ks999_nativeSettingRowABI()) return nil;
    @try {
        KS999FilterScope mode = ai ? ks999_aiFilterMode() : ks999_liveFilterMode();
        KSSettingItemCell *all = ks999_makeScopeRow(
            ai ? @"过滤全部 AI 视频" : @"过滤全部直播",
            ai ? KS999AIAllRow : KS999LiveAllRow, ai ? @"sparkles" : @"video.slash",
            ai ? @"在各信息流过滤带 AI 标记的视频，自动关闭仅精选过滤 AI 视频。"
               : @"过滤各信息流中的直播卡片，自动关闭仅精选选项。", mode == KS999FilterAll);
        KSSettingItemCell *featured = ks999_makeScopeRow(
            ai ? @"只过滤精选 AI 视频" : @"只过滤精选直播",
            ai ? KS999AIFeaturedRow : KS999LiveFeaturedRow, ai ? @"star" : @"star.slash",
            ai ? @"只在精选过滤带 AI 标记的视频，自动关闭全部过滤 AI 视频。"
               : @"只过滤精选中的直播卡片，自动关闭全部过滤。", mode == KS999FilterFeatured);
        if (!all || !featured || all == featured || all.rightSwitch == featured.rightSwitch) return nil;
        all.delegate = page;
        featured.delegate = page;
        if (all.delegate != page || featured.delegate != page) return nil;
        KS999ScopePair *pair = [KS999ScopePair new];
        pair.allItem = all.baseSettingItem;
        pair.featuredItem = featured.baseSettingItem;
        pair.allCell = all;
        pair.featuredCell = featured;
        return pair;
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

static BOOL ks999_addOptionalCaptionCleanupSettings(KS999SettingsController *page) {
    if (!NSThread.isMainThread || !page) return NO;
    @try {
        if (!ks999_nativeSettingRowABI()) return NO;
        KSSettingItemCell *cell = ks999_makeScopeRow(
            @"文案去除 #话题和 @提及", KS999CaptionCleanupKey, @"text.alignleft",
            @"下次生成作品文案时生效，不修改原文。", ks999_isCaptionCleanupEnabled());
        if (!cell) return NO;
        cell.delegate = page;
        if (cell.delegate != page) return NO;
        page.captionCleanupItem = cell.baseSettingItem;
        page.captionCleanupCell = cell;
        return YES;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static BOOL ks999_addOptionalHomeChannelSettings(KS999SettingsController *page) {
    // Any private ABI/factory exception omits only this new navigation row.
    if (!NSThread.isMainThread || !page || !ks999_publishTimeNativeABI()) return NO;
    @try {
        Class itemClass = NSClassFromString(@"KSSettingItem");
        KSSettingItem *item = ks999_makeNativeSetting(@"首页频道", @"com.ygxmm.ks999.home-channel-settings", NO);
        if (![item isKindOfClass:itemClass]) return NO;
        item.settingItemType = 2;
        item.image = ks999_systemIcon(@"line.3.horizontal.decrease");
        item.indicatorImage = ks999_systemIcon(@"chevron.forward");
        item.firstInCard = YES;
        item.lastInCard = YES;
        item.cardShowsSeparator = NO;
        KSSettingItemCell *cell = ks999_makeNativeSettingCell(item, nil);
        if (![cell isKindOfClass:NSClassFromString(@"KSSettingItemCell")] || cell.baseSettingItem != item) return NO;
        CGFloat height = [cell.class cellHeightWithItem:item];
        if (!isfinite(height) || height <= 0) return NO;
        KS999HomeChannelRow *row = [KS999HomeChannelRow new];
        row.nativeCell = cell;
        row.item = item;
        row.isAccessibilityElement = YES;
        row.accessibilityLabel = item.title;
        row.accessibilityTraits = UIAccessibilityTraitButton;
        row.accessibilityIdentifier = @"com.ygxmm.ks999.home-channel-settings";
        row.accessibilityHint = @"打开自定义隐藏，逐个设置频道与排序按钮。";
        __weak KS999SettingsController *weakPage = page;
        __weak KS999HomeChannelRow *weakRow = row;
        row.activate = ^BOOL { return [weakPage ks999_openHomeChannelPage:weakRow]; };
        [row addTarget:row action:@selector(ks999_handleTap) forControlEvents:UIControlEventTouchUpInside];
        cell.userInteractionEnabled = NO;
        cell.accessibilityElementsHidden = YES;
        cell.translatesAutoresizingMaskIntoConstraints = NO;
        [row addSubview:cell];
        [NSLayoutConstraint activateConstraints:@[
            [row.heightAnchor constraintEqualToConstant:height],
            [cell.topAnchor constraintEqualToAnchor:row.topAnchor],
            [cell.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
            [cell.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
            [cell.trailingAnchor constraintEqualToAnchor:row.trailingAnchor]
        ]];
        page.homeChannelRow = row;
        return YES;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static BOOL ks999_addOptionalBottomTabSettings(KS999SettingsController *page) {
    if (!NSThread.isMainThread || !page) return NO;
    @try {
        if (!ks999_publishTimeNativeABI()) return NO;
        KSSettingItem *item = ks999_makeNativeSetting(@"底栏隐藏", KS999BottomTabSettingsKey, NO);
        if (![item isKindOfClass:NSClassFromString(@"KSSettingItem")] ||
            ![item.settingKey isEqualToString:KS999BottomTabSettingsKey]) return NO;
        item.settingItemType = 2;
        item.image = ks999_systemIcon(@"eye.slash");
        item.indicatorImage = ks999_systemIcon(@"chevron.forward");
        KSSettingItemCell *cell = ks999_makeNativeSettingCell(item, nil);
        if (![cell isKindOfClass:NSClassFromString(@"KSSettingItemCell")] || cell.baseSettingItem != item) return NO;
        CGFloat height = [cell.class cellHeightWithItem:item];
        if (!isfinite(height) || height <= 0) return NO;
        KS999HomeChannelRow *row = [KS999HomeChannelRow new];
        row.nativeCell = cell;
        row.item = item;
        row.isAccessibilityElement = YES;
        row.accessibilityLabel = item.title;
        row.accessibilityTraits = UIAccessibilityTraitButton;
        row.accessibilityIdentifier = KS999BottomTabSettingsKey;
        row.accessibilityHint = @"打开独立的底栏功能隐藏设置。";
        __weak KS999SettingsController *weakPage = page;
        __weak KS999HomeChannelRow *weakRow = row;
        row.activate = ^BOOL { return [weakPage ks999_openBottomTabPage:weakRow]; };
        [row addTarget:row action:@selector(ks999_handleTap) forControlEvents:UIControlEventTouchUpInside];
        cell.userInteractionEnabled = NO;
        cell.accessibilityElementsHidden = YES;
        cell.translatesAutoresizingMaskIntoConstraints = NO;
        [row addSubview:cell];
        [NSLayoutConstraint activateConstraints:@[
            [row.heightAnchor constraintEqualToConstant:height],
            [cell.topAnchor constraintEqualToAnchor:row.topAnchor],
            [cell.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
            [cell.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
            [cell.trailingAnchor constraintEqualToAnchor:row.trailingAnchor]
        ]];
        page.bottomTabRow = row;
        return YES;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static BOOL ks999_addOptionalFeaturedVideoLimitSettings(KS999SettingsController *page) {
    // Reuse the existing UIControl navigation-row owner; failures omit only this card.
    if (!NSThread.isMainThread || !page || !ks999_publishTimeNativeABI()) return NO;
    @try {
        Class itemClass = NSClassFromString(@"KSSettingItem");
        NSUInteger days = ks999_featuredVideoDays();
        KSSettingItem *item = ks999_makeNativeSetting(ks999_featuredVideoLimitTitle(days),
                                                       KS999FeaturedVideoDaysKey, NO);
        if (![item isKindOfClass:itemClass]) return NO;
        item.currentValue = @(days);
        item.settingItemType = 2;
        item.image = ks999_systemIcon(@"clock");
        item.indicatorImage = ks999_systemIcon(@"chevron.forward");
        item.firstInCard = YES;
        item.lastInCard = YES;
        item.cardShowsSeparator = NO;
        KSSettingItemCell *cell = ks999_makeNativeSettingCell(item, nil);
        if (![cell isKindOfClass:NSClassFromString(@"KSSettingItemCell")] || cell.baseSettingItem != item) return NO;
        CGFloat height = [cell.class cellHeightWithItem:item];
        if (!isfinite(height) || height <= 0) return NO;

        KS999HomeChannelRow *row = [KS999HomeChannelRow new];
        row.nativeCell = cell;
        row.item = item;
        row.isAccessibilityElement = YES;
        row.accessibilityLabel = item.title;
        row.accessibilityValue = ks999_featuredVideoLimitSummary(days);
        row.accessibilityTraits = UIAccessibilityTraitButton;
        row.accessibilityIdentifier = KS999FeaturedVideoDaysKey;
        row.accessibilityHint = @"按视频发布时间限制精选内容；0 关闭。保存后精选生效。";
        __weak KS999SettingsController *weakPage = page;
        __weak KS999HomeChannelRow *weakRow = row;
        row.activate = ^BOOL { return [weakPage ks999_openFeaturedVideoLimitEditor:weakRow]; };
        [row addTarget:row action:@selector(ks999_handleTap) forControlEvents:UIControlEventTouchUpInside];
        cell.userInteractionEnabled = NO;
        cell.accessibilityElementsHidden = YES;
        cell.translatesAutoresizingMaskIntoConstraints = NO;
        [row addSubview:cell];
        [NSLayoutConstraint activateConstraints:@[
            [row.heightAnchor constraintEqualToConstant:height],
            [cell.topAnchor constraintEqualToAnchor:row.topAnchor],
            [cell.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
            [cell.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
            [cell.trailingAnchor constraintEqualToAnchor:row.trailingAnchor]
        ]];
        page.featuredVideoLimitRow = row;
        return YES;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static BOOL ks999_addOptionalCommercialPromotionSettings(KS999SettingsController *page) {
    // Failure omits only this independent card; it cannot block legacy settings.
    if (!NSThread.isMainThread || !page) return NO;
    @try {
        Class itemClass = NSClassFromString(@"KSSettingItem");
        KSSettingItem *item = ks999_makeNativeSetting(@"屏蔽视频推广条", KS999CommercialPromotionHiddenKey, YES);
        if (![item isKindOfClass:itemClass] ||
            ![item.settingKey isEqualToString:KS999CommercialPromotionHiddenKey]) return NO;
        item.image = ks999_systemIcon(@"rectangle.slash");
        item.currentValue = @(ks999_isCommercialPromotionHiddenEnabled());
        item.firstInCard = YES;
        item.lastInCard = YES;
        item.cardShowsSeparator = NO;
        KSSettingItemCell *cell = ks999_makeNativeSettingCell(item, nil);
        if (!ks999_validNativeSwitchCell(cell, item)) return NO;
        CGFloat height = [cell.class cellHeightWithItem:item];
        if (!isfinite(height) || height <= 0) return NO;

        cell.delegate = page;
        cell.accessibilityIdentifier = @"com.ygxmm.ks999.commercial-promotion-row";
        cell.rightSwitch.accessibilityIdentifier = @"com.ygxmm.ks999.commercial-promotion-switch";
        cell.rightSwitch.accessibilityLabel = item.title;
        cell.rightSwitch.accessibilityHint = @"隐藏小说短剧、PLC 挂载、商品和广告操作条（可能同时隐藏解锁入口）；不改变播放或购买权限。";
        page.commercialPromotionItem = item;
        page.commercialPromotionCell = cell;
        page.commercialPromotionHeight = height;
        return YES;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static BOOL ks999_addOptionalAdFloatSettings(KS999SettingsController *page) {
    if (!NSThread.isMainThread || !ks999_publishTimeNativeABI()) return NO;
    Class itemClass = NSClassFromString(@"KSSettingItem");
    KSSettingItem *item = ks999_makeNativeSetting(@"屏蔽广告浮窗", KS999AdFloatHiddenKey, YES);
    if (![item isKindOfClass:itemClass]) return NO;
    item.image = ks999_systemIcon(@"rectangle.badge.xmark");
    item.currentValue = @(ks999_isAdFloatHiddenEnabled());
    item.firstInCard = YES;
    item.lastInCard = YES;
    item.cardShowsSeparator = NO;
    KSSettingItemCell *cell = ks999_makeNativeSettingCell(item, nil);
    if (!ks999_validNativeSwitchCell(cell, item)) return NO;
    CGFloat height = [cell.class cellHeightWithItem:item];
    if (!isfinite(height) || height <= 0) return NO;
    page.adFloatCell = cell;
    page.adFloatHeight = height;
    cell.delegate = page;
    cell.accessibilityIdentifier = @"com.ygxmm.ks999.ad-float-row";
    cell.rightSwitch.accessibilityIdentifier = @"com.ygxmm.ks999.ad-float-switch";
    cell.rightSwitch.accessibilityLabel = item.title;
    cell.rightSwitch.accessibilityHint = @"隐藏已识别的悬浮推广挂件，不屏蔽正常弹窗和播放控件。";
    return YES;
}

static BOOL ks999_addOptionalStartupMuteSettings(KS999SettingsController *page) {
    // Any native factory/ABI failure omits only this card; legacy settings remain available.
    if (!NSThread.isMainThread || !page) return NO;
    @try {
        Class itemClass = NSClassFromString(@"KSSettingItem");
        KSSettingItem *item = ks999_makeNativeSetting(@"启动默认静音增强", KS999StartupMuteEnabledKey, YES);
        if (![item isKindOfClass:itemClass] ||
            ![item.settingKey isEqualToString:KS999StartupMuteEnabledKey]) return NO;
        item.image = ks999_systemIcon(@"speaker.slash");
        item.currentValue = @(ks999_isStartupMuteEnabled());
        item.firstInCard = YES;
        item.lastInCard = YES;
        item.cardShowsSeparator = NO;
        KSSettingItemCell *cell = ks999_makeNativeSettingCell(item, nil);
        if (!ks999_validNativeSwitchCell(cell, item)) return NO;
        CGFloat height = [cell.class cellHeightWithItem:item];
        if (!isfinite(height) || height <= 0) return NO;

        cell.delegate = page;
        cell.accessibilityIdentifier = KS999StartupMuteEnabledKey;
        cell.rightSwitch.accessibilityIdentifier = @"com.ygxmm.ks999.startup-mute-switch";
        cell.rightSwitch.accessibilityLabel = item.title;
        cell.rightSwitch.accessibilityHint = @"下次冷启动仅在快手首次播放时静音；手动开声后本次运行不再强制静音；不修改系统音量";
        page.startupMuteItem = item;
        page.startupMuteCell = cell;
        page.startupMuteHeight = height;
        return YES;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static BOOL ks999_addOptionalAutoScrollNextSettings(KS999SettingsController *page) {
    // Any native factory failure omits only this new preference card.
    if (!NSThread.isMainThread || !page) return NO;
    @try {
        Class itemClass = NSClassFromString(@"KSSettingItem");
        KSSettingItem *item = ks999_makeNativeSetting(@"自动滑动（自动切换下一条）",
                                                       KS999AutoScrollNextEnabledKey, YES);
        if (![item isKindOfClass:itemClass] ||
            ![item.settingKey isEqualToString:KS999AutoScrollNextEnabledKey]) return NO;
        item.image = ks999_systemIcon(@"forward.end.fill");
        item.currentValue = @(ks999_isAutoScrollNextEnabled());
        item.firstInCard = YES;
        item.lastInCard = YES;
        item.cardShowsSeparator = NO;
        KSSettingItemCell *cell = ks999_makeNativeSettingCell(item, nil);
        if (!ks999_validNativeSwitchCell(cell, item)) return NO;
        CGFloat height = [cell.class cellHeightWithItem:item];
        if (!isfinite(height) || height <= 0) return NO;

        cell.delegate = page;
        cell.accessibilityIdentifier = KS999AutoScrollNextEnabledKey;
        cell.rightSwitch.accessibilityIdentifier = @"com.ygxmm.ks999.auto-scroll-next-switch";
        cell.rightSwitch.accessibilityLabel = item.title;
        cell.rightSwitch.accessibilityHint = @"使用快手原生自动切换下一条；不通过定时模拟滑动。";
        page.autoScrollNextItem = item;
        page.autoScrollNextCell = cell;
        page.autoScrollNextHeight = height;
        return YES;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static BOOL ks999_addOptionalShareSaveSettings(KS999SettingsController *page) {
    // Failure omits only this independent download card; legacy settings stay intact.
    if (!NSThread.isMainThread || !page) return NO;
    @try {
        Class itemClass = NSClassFromString(@"KSSettingItem");
        KSSettingItem *item = ks999_makeNativeSetting(@"长按分享下载原画", KS999ShareSaveEnabledKey, YES);
        if (![item isKindOfClass:itemClass] ||
            ![item.settingKey isEqualToString:KS999ShareSaveEnabledKey]) return NO;
        item.image = ks999_systemIcon(@"square.and.arrow.down");
        item.currentValue = @(ks999_isShareSaveEnabled());
        item.firstInCard = YES;
        item.lastInCard = YES;
        item.cardShowsSeparator = NO;
        KSSettingItemCell *cell = ks999_makeNativeSettingCell(item, nil);
        if (!ks999_validNativeSwitchCell(cell, item)) return NO;
        CGFloat height = [cell.class cellHeightWithItem:item];
        if (!isfinite(height) || height <= 0) return NO;

        cell.delegate = page;
        cell.accessibilityIdentifier = @"com.ygxmm.ks999.share-save-row";
        cell.rightSwitch.accessibilityIdentifier = @"com.ygxmm.ks999.share-save-switch";
        cell.rightSwitch.accessibilityLabel = item.title;
        cell.rightSwitch.accessibilityHint = @"长按分享，滑到毛玻璃菜单中的选项后松手。优先最高画质的可用文件；轻点侧边圆环取消。";
        page.shareSaveItem = item;
        page.shareSaveCell = cell;
        page.shareSaveHeight = height;
        return YES;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

static BOOL ks999_addOptionalPublishTimeSettings(KS999SettingsController *page) {
    // ABI/factory failure only omits the navigation row, never the legacy five.
    if (!NSThread.isMainThread || !ks999_publishTimeNativeABI()) return NO;
    Class itemClass = NSClassFromString(@"KSSettingItem");
    KSSettingItem *publishTimeItem = ks999_makeNativeSetting(@"发布时间", @"com.ygxmm.ks999.publish-time-settings", NO);
    if (![publishTimeItem isKindOfClass:itemClass]) return NO;
    publishTimeItem.settingItemType = 2;
    publishTimeItem.image = ks999_systemIcon(@"clock");
    publishTimeItem.indicatorImage = ks999_systemIcon(@"chevron.forward");
    publishTimeItem.firstInCard = NO;
    publishTimeItem.lastInCard = YES;
    publishTimeItem.cardShowsSeparator = NO;
    KSSettingItemCell *publishTimeCell = ks999_makeNativeSettingCell(publishTimeItem, nil);
    if (![publishTimeCell isKindOfClass:NSClassFromString(@"KSSettingItemCell")] ||
        publishTimeCell.baseSettingItem != publishTimeItem) return NO;
    CGFloat publishTimeHeight = [publishTimeCell.class cellHeightWithItem:publishTimeItem];
    if (!isfinite(publishTimeHeight) || publishTimeHeight <= 0) return NO;
    KS999PublishTimeRow *row = [KS999PublishTimeRow new];
    row.nativeCell = publishTimeCell;
    row.item = publishTimeItem;
    row.isAccessibilityElement = YES;
    row.accessibilityLabel = publishTimeItem.title;
    row.accessibilityTraits = UIAccessibilityTraitButton;
    row.accessibilityIdentifier = @"com.ygxmm.ks999.publish-time-settings";
    row.accessibilityHint = @"打开发布时间开关与颜色代码设置。";
    __weak KS999SettingsController *weakPage = page;
    __weak KS999PublishTimeRow *weakRow = row;
    row.activate = ^BOOL { return [weakPage ks999_openPublishTimePage:weakRow]; };
    [row addTarget:row action:@selector(ks999_handleTap) forControlEvents:UIControlEventTouchUpInside];
    publishTimeCell.userInteractionEnabled = NO;
    publishTimeCell.accessibilityElementsHidden = YES;
    publishTimeCell.translatesAutoresizingMaskIntoConstraints = NO;
    [row addSubview:publishTimeCell];
    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintEqualToConstant:publishTimeHeight],
        [publishTimeCell.topAnchor constraintEqualToAnchor:row.topAnchor],
        [publishTimeCell.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
        [publishTimeCell.leadingAnchor constraintEqualToAnchor:row.leadingAnchor],
        [publishTimeCell.trailingAnchor constraintEqualToAnchor:row.trailingAnchor]
    ]];
    page.publishTimeRow = row;
    return YES;
}

void ks999_openSettings(UIResponder *source) {
    if (!NSThread.isMainThread || !ks999_nativeSettingsAvailable()) return;
    UIResponder *responder = source;
    while (responder && ![responder isKindOfClass:UIViewController.class]) responder = responder.nextResponder;
    UIViewController *owner = (UIViewController *)responder;
    UINavigationController *navigation = owner.navigationController;
    if (!owner.viewIfLoaded.window || navigation.topViewController != owner ||
        owner.presentedViewController || owner.isBeingDismissed ||
        owner.isMovingFromParentViewController || navigation.transitionCoordinator) return;
    Class itemClass = NSClassFromString(@"KSSettingItem");
    KSSettingItem *splashItem = ks999_makeNativeSetting(@"去掉开屏广告", KS999SplashAdRemovalKey, YES);
    if (![splashItem isKindOfClass:itemClass]) return;
    splashItem.image = ks999_splashAdIcon();
    splashItem.currentValue = @(ks999_isSplashAdRemovalEnabled());
    splashItem.firstInCard = YES;
    splashItem.lastInCard = NO;
    splashItem.cardShowsSeparator = YES;

    KSSettingItem *bottomBarItem = ks999_makeNativeSetting(KS999DisplayName, KS999BottomBarTransparentKey, YES);
    if (![bottomBarItem isKindOfClass:itemClass]) return;
    bottomBarItem.image = ks999_systemIcon(@"menubar.rectangle");
    bottomBarItem.currentValue = @(ks999_isBottomBarTransparentEnabled());
    bottomBarItem.firstInCard = NO;
    bottomBarItem.lastInCard = NO;
    bottomBarItem.cardShowsSeparator = YES;

    KSSettingItem *featuredAdFilterItem = ks999_makeNativeSetting(@"过滤广告", KS999FeaturedAdFilterKey, YES);
    if (![featuredAdFilterItem isKindOfClass:itemClass]) return;
    featuredAdFilterItem.image = ks999_systemIcon(@"line.3.horizontal.decrease.circle");
    featuredAdFilterItem.currentValue = @(ks999_isFeaturedAdFilterEnabled());
    featuredAdFilterItem.firstInCard = NO;
    featuredAdFilterItem.lastInCard = NO;
    featuredAdFilterItem.cardShowsSeparator = YES;

    KSSettingItem *commentInputHiddenItem = ks999_makeNativeSetting(@"隐藏底部评论栏", KS999CommentInputHiddenKey, YES);
    if (![commentInputHiddenItem isKindOfClass:itemClass]) return;
    commentInputHiddenItem.image = ks999_systemIcon(@"eye.slash");
    commentInputHiddenItem.currentValue = @(ks999_isCommentInputHiddenEnabled());
    commentInputHiddenItem.firstInCard = NO;
    commentInputHiddenItem.lastInCard = NO;
    commentInputHiddenItem.cardShowsSeparator = YES;

    KSSettingItem *hotEntryHiddenItem = ks999_makeNativeSetting(@"隐藏底部入口横条", KS999HotEntryHiddenKey, YES);
    if (![hotEntryHiddenItem isKindOfClass:itemClass]) return;
    hotEntryHiddenItem.image = ks999_systemIcon(@"flame");
    hotEntryHiddenItem.currentValue = @(ks999_isHotEntryHiddenEnabled());
    hotEntryHiddenItem.firstInCard = NO;
    KS999SettingsController *page = [KS999SettingsController new];
    page.livePair = ks999_makeScopePair(page, NO);
    page.aiPair = ks999_makeScopePair(page, YES);
    ks999_addOptionalCaptionCleanupSettings(page);
    ks999_addOptionalAdFloatSettings(page); // A failed optional row cannot abort the old page.
    ks999_addOptionalCommercialPromotionSettings(page); // Independent from permissions and the ad-float toggle.
    ks999_addOptionalStartupMuteSettings(page); // Failure omits only the new startup-mute card.
    ks999_addOptionalAutoScrollNextSettings(page); // Failure omits only the new auto-next card.
    ks999_addOptionalShareSaveSettings(page); // Failure omits only the new download card.
    ks999_addOptionalHomeChannelSettings(page); // Failure omits only the new navigation row.
    ks999_addOptionalBottomTabSettings(page); // Failure omits only the bottom-tab entry.
    ks999_addOptionalFeaturedVideoLimitSettings(page); // Failure omits only the new limit card.
    BOOL hasPublishTimeSettings = ks999_addOptionalPublishTimeSettings(page);
    hotEntryHiddenItem.lastInCard = !hasPublishTimeSettings;
    hotEntryHiddenItem.cardShowsSeparator = hasPublishTimeSettings;

    KSSettingItemCell *splashCell = ks999_makeNativeSettingCell(splashItem, nil);
    KSSettingItemCell *bottomBarCell = ks999_makeNativeSettingCell(bottomBarItem, nil);
    KSSettingItemCell *featuredAdFilterCell = ks999_makeNativeSettingCell(featuredAdFilterItem, nil);
    KSSettingItemCell *commentInputHiddenCell = ks999_makeNativeSettingCell(commentInputHiddenItem, nil);
    KSSettingItemCell *hotEntryHiddenCell = ks999_makeNativeSettingCell(hotEntryHiddenItem, nil);
    if (!ks999_validNativeSwitchCell(splashCell, splashItem) ||
        !ks999_validNativeSwitchCell(bottomBarCell, bottomBarItem) ||
        !ks999_validNativeSwitchCell(featuredAdFilterCell, featuredAdFilterItem) ||
        !ks999_validNativeSwitchCell(commentInputHiddenCell, commentInputHiddenItem) ||
        !ks999_validNativeSwitchCell(hotEntryHiddenCell, hotEntryHiddenItem)) return;
    CGFloat splashHeight = [splashCell.class cellHeightWithItem:splashItem];
    CGFloat bottomBarHeight = [bottomBarCell.class cellHeightWithItem:bottomBarItem];
    CGFloat featuredAdFilterHeight = [featuredAdFilterCell.class cellHeightWithItem:featuredAdFilterItem];
    CGFloat commentInputHiddenHeight = [commentInputHiddenCell.class cellHeightWithItem:commentInputHiddenItem];
    CGFloat hotEntryHiddenHeight = [hotEntryHiddenCell.class cellHeightWithItem:hotEntryHiddenItem];
    if (!isfinite(splashHeight) || splashHeight <= 0 ||
        !isfinite(bottomBarHeight) || bottomBarHeight <= 0 ||
        !isfinite(featuredAdFilterHeight) || featuredAdFilterHeight <= 0 ||
        !isfinite(commentInputHiddenHeight) || commentInputHiddenHeight <= 0 ||
        !isfinite(hotEntryHiddenHeight) || hotEntryHiddenHeight <= 0) return;

    page.splashCell = splashCell;
    page.bottomBarCell = bottomBarCell;
    page.featuredAdFilterCell = featuredAdFilterCell;
    page.commentInputHiddenCell = commentInputHiddenCell;
    page.hotEntryHiddenCell = hotEntryHiddenCell;
    page.splashHeight = splashHeight;
    page.bottomBarHeight = bottomBarHeight;
    page.featuredAdFilterHeight = featuredAdFilterHeight;
    page.commentInputHiddenHeight = commentInputHiddenHeight;
    page.hotEntryHiddenHeight = hotEntryHiddenHeight;
    splashCell.accessibilityIdentifier = @"com.ygxmm.ks999.splash-row";
    bottomBarCell.accessibilityIdentifier = @"com.ygxmm.ks999.bottom-bar-row";
    featuredAdFilterCell.accessibilityIdentifier = @"com.ygxmm.ks999.featured-ad-filter-row";
    commentInputHiddenCell.accessibilityIdentifier = @"com.ygxmm.ks999.comment-input-hidden-row";
    splashCell.rightSwitch.accessibilityLabel = splashItem.title;
    bottomBarCell.rightSwitch.accessibilityLabel = bottomBarItem.title;
    featuredAdFilterCell.rightSwitch.accessibilityLabel = featuredAdFilterItem.title;
    commentInputHiddenCell.rightSwitch.accessibilityLabel = commentInputHiddenItem.title;
    featuredAdFilterCell.rightSwitch.accessibilityIdentifier = @"com.ygxmm.ks999.featured-ad-filter-switch";
    commentInputHiddenCell.rightSwitch.accessibilityIdentifier = @"com.ygxmm.ks999.comment-input-hidden-switch";
    commentInputHiddenCell.rightSwitch.accessibilityHint = @"隐藏整条评论输入栏及旁边按钮，不删除评论数据。";
    splashCell.delegate = page;
    bottomBarCell.delegate = page;
    featuredAdFilterCell.delegate = page;
    commentInputHiddenCell.delegate = page;
    hotEntryHiddenCell.accessibilityIdentifier = @"com.ygxmm.ks999.hot-entry-hidden-row";
    hotEntryHiddenCell.rightSwitch.accessibilityLabel = hotEntryHiddenItem.title;
    hotEntryHiddenCell.rightSwitch.accessibilityIdentifier = @"com.ygxmm.ks999.hot-entry-hidden-switch";
    hotEntryHiddenCell.rightSwitch.accessibilityHint = @"隐藏此底部入口位的热点、相关搜索等横条，由原生自动重排作者、文案及右侧操作。";
    hotEntryHiddenCell.delegate = page;
    page.title = KS999DisplayName;
    page.nativeBackground = owner.viewIfLoaded.backgroundColor;
    for (UIView *view in owner.viewIfLoaded.subviews) {
        if ([view isKindOfClass:UITableView.class]) { page.nativeBackground = view.backgroundColor; break; }
    }
    [navigation pushViewController:page animated:YES];
}
