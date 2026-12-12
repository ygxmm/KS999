#import "KS999SettingsController.h"
#import "KS999AboutController.h"
#import "KS999NativeFactory.h"
#import "KS999Config.h"
#import "KS999BottomBar.h"
#import "KS999HotEntry.h"
#import <objc/message.h>
#import <math.h>

NSString *const KS999DisplayName = @"视频全屏+底栏透明";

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

// 设置页的背景覆盖导航区，开关沿用快手的原生控件。
@interface KS999SettingsController : UIViewController
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) KSSettingItemCell *splashCell;
@property (nonatomic, strong) KSSettingItemCell *bottomBarCell;
@property (nonatomic, strong) KSSettingItemCell *featuredAdFilterCell;
@property (nonatomic, strong) KSSettingItemCell *commentInputHiddenCell;
@property (nonatomic, strong) KSSettingItemCell *hotEntryHiddenCell;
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
    UIStackView *group = [[UIStackView alloc] initWithArrangedSubviews:@[
        heading, self.splashCell, self.bottomBarCell, self.featuredAdFilterCell, self.commentInputHiddenCell, self.hotEntryHiddenCell
    ]];
    group.axis = UILayoutConstraintAxisVertical;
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
    if ([navigation.topViewController isKindOfClass:KS999AboutController.class] &&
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
- (void)settingItemCell:(KSSettingItemCell *)cell didChangeSwitcher:(UISwitch *)sender {
    if (!NSThread.isMainThread || !cell ||
        ![cell isKindOfClass:NSClassFromString(@"KSSettingItemCell")] ||
        ![sender isKindOfClass:UISwitch.class]) return;
    if (cell != self.splashCell && cell != self.bottomBarCell &&
        cell != self.featuredAdFilterCell && cell != self.commentInputHiddenCell &&
        cell != self.hotEntryHiddenCell) return;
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
    }
}
@end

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
    hotEntryHiddenItem.lastInCard = YES;
    hotEntryHiddenItem.cardShowsSeparator = NO;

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

    KS999SettingsController *page = [KS999SettingsController new];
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
