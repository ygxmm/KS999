#import "KS999BottomTabSettingsController.h"
#import "KS999BottomTabs.h"
#import "KS999NativeFactory.h"
#import "KS999SettingsController.h"
#import <math.h>

@interface KS999BottomTabBinding : NSObject
@property (nonatomic, strong) NSDictionary<NSString *, id> *entry;
@property (nonatomic, copy) NSString *key;
@property (nonatomic, strong) KSSettingItem *item;
@property (nonatomic, strong) KSSettingItemCell *cell;
@property (nonatomic, weak) UISwitch *toggle;
@end
@implementation KS999BottomTabBinding
@end

static UILabel *KS999BottomTabFootnote(NSString *text) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.numberOfLines = 0;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = UIColor.secondaryLabelColor;
    return label;
}

@interface KS999BottomTabSettingsController ()
@property (nonatomic, strong) UIColor *nativeBackground;
@property (nonatomic, weak) UIViewController *navigationOwner;
@property (nonatomic, weak) UINavigationController *managedNavigation;
@property (nonatomic) BOOL previousNavigationHidden;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *rows;
@property (nonatomic, strong) UILabel *catalogStatus;
@property (nonatomic, strong) UILabel *actionStatus;
@property (nonatomic, strong) UIBarButtonItem *resetItem;
@property (nonatomic, strong) NSArray<NSDictionary<NSString *, id> *> *catalog;
@property (nonatomic, copy) NSArray<KS999BottomTabBinding *> *bindings;
@property (nonatomic) BOOL pageVisible;
@property (nonatomic) BOOL busy;
@property (nonatomic) BOOL refreshPending;
@property (nonatomic) BOOL refreshScheduled;
- (void)ks999_readAndRender;
- (void)ks999_scheduleRefresh;
@end

@implementation KS999BottomTabSettingsController
- (void)ks999_applyAppearance {
    UIColor *background = self.nativeBackground ?: UIColor.systemGroupedBackgroundColor;
    UIColor *resolved = [background resolvedColorWithTraitCollection:self.traitCollection];
    if (CGColorGetAlpha(resolved.CGColor) < 1) background = UIColor.systemGroupedBackgroundColor;
    self.view.backgroundColor = self.scrollView.backgroundColor = background;
    self.view.opaque = self.scrollView.opaque = YES;
    UINavigationBarAppearance *appearance = [self.navigationController.navigationBar.standardAppearance copy] ?:
        [UINavigationBarAppearance new];
    [appearance configureWithOpaqueBackground];
    appearance.backgroundColor = background;
    appearance.shadowColor = UIColor.clearColor;
    self.navigationItem.standardAppearance = appearance;
    self.navigationItem.scrollEdgeAppearance = appearance;
    self.navigationItem.compactAppearance = appearance;
    if (@available(iOS 15.0, *)) self.navigationItem.compactScrollEdgeAppearance = appearance;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"底栏隐藏";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.edgesForExtendedLayout = UIRectEdgeAll;
    self.extendedLayoutIncludesOpaqueBars = YES;
    self.resetItem = [[UIBarButtonItem alloc] initWithTitle:@"恢复全部" style:UIBarButtonItemStylePlain
        target:self action:@selector(ks999_reset:)];
    self.resetItem.accessibilityIdentifier = @"com.ygxmm.ks999.bottom-tab-reset";
    self.navigationItem.rightBarButtonItem = self.resetItem;

    UIScrollView *scroll = [UIScrollView new];
    self.scrollView = scroll;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:scroll];
    self.rows = [UIStackView new];
    self.rows.axis = UILayoutConstraintAxisVertical;
    self.rows.hidden = YES;
    self.catalogStatus = KS999BottomTabFootnote(nil);
    self.catalogStatus.accessibilityIdentifier = @"com.ygxmm.ks999.bottom-tab-catalog-status";
    self.catalogStatus.hidden = YES;
    self.actionStatus = KS999BottomTabFootnote(nil);
    self.actionStatus.accessibilityIdentifier = @"com.ygxmm.ks999.bottom-tab-action-status";
    self.actionStatus.hidden = YES;
    UILabel *help = KS999BottomTabFootnote(@"打开开关可隐藏对应功能，关闭则显示。剩余功能会自动均分，请至少保留一个可切页入口。\n隐藏“我”后，双指长按底栏可重新打开 KS999。");
    UIStackView *group = [[UIStackView alloc] initWithArrangedSubviews:@[
        help, self.rows, self.catalogStatus, self.actionStatus
    ]];
    group.axis = UILayoutConstraintAxisVertical;
    group.spacing = 12;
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
        [group.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-38]
    ]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(ks999_directoryChanged:)
        name:KS999BottomTabCatalogDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(ks999_directoryChanged:)
        name:UIApplicationDidBecomeActiveNotification object:nil];
    [self ks999_applyAppearance];
    [self ks999_readAndRender];
}

- (BOOL)ks999_isVisibleTop {
    if (!NSThread.isMainThread || !self.pageVisible ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    UINavigationController *navigation = self.managedNavigation;
    UIViewController *owner = self.navigationOwner;
    UIWindow *window = self.viewIfLoaded.window;
    return navigation && owner && self.navigationController == navigation && navigation.topViewController == self &&
        window && window == navigation.viewIfLoaded.window &&
        [navigation.viewControllers indexOfObjectIdenticalTo:owner] != NSNotFound &&
        !navigation.presentedViewController && !self.presentedViewController &&
        !self.isBeingDismissed && !self.isMovingFromParentViewController;
}

- (BOOL)ks999_canChangeSettings {
    return [self ks999_isVisibleTop] && !self.transitionCoordinator && !self.managedNavigation.transitionCoordinator;
}

- (void)ks999_showFeedback:(NSString *)message {
    self.actionStatus.text = message;
    self.actionStatus.hidden = !message.length;
    if (message.length && UIAccessibilityIsVoiceOverRunning())
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, message);
}

- (void)ks999_retireRows {
    NSArray<KS999BottomTabBinding *> *prior = self.bindings;
    self.bindings = @[]; // Revoke ownership before any delegate or view mutation.
    for (KS999BottomTabBinding *binding in prior) {
        KSSettingItemCell *cell = binding.cell;
        @try { if (cell.delegate == self) cell.delegate = nil; }
        @catch (__unused NSException *exception) { /* Already retired. */ }
        if (cell.superview == self.rows) {
            [self.rows removeArrangedSubview:cell];
            [cell removeFromSuperview];
        }
    }
    self.rows.hidden = YES;
}

- (void)ks999_showNativeFailure {
    [self ks999_retireRows];
    self.catalogStatus.text = @"暂时无法显示原生底栏开关，请返回后重试。仍可恢复全部。";
    self.catalogStatus.hidden = NO;
}

- (BOOL)ks999_buildRowsWithHiddenIDs:(NSSet<NSString *> *)hidden {
    if (!ks999_nativeSettingRowABI()) return NO;
    NSMutableArray<KS999BottomTabBinding *> *prepared = [NSMutableArray arrayWithCapacity:self.catalog.count];
    NSMutableSet<NSString *> *identifiers = [NSMutableSet setWithCapacity:self.catalog.count];
    Class cellClass = NSClassFromString(@"KSSettingItemCell");
    for (NSDictionary<NSString *, id> *entry in self.catalog) {
        if (![entry isKindOfClass:NSDictionary.class]) return NO;
        NSString *identifier = entry[@"id"];
        NSString *title = entry[@"title"];
        if (![identifier isKindOfClass:NSString.class] || !identifier.length ||
            ![title isKindOfClass:NSString.class] || !title.length ||
            ![entry[@"navigation"] isKindOfClass:NSNumber.class] || [identifiers containsObject:identifier]) return NO;
        [identifiers addObject:identifier];
        NSString *key = [@"com.ygxmm.ks999.bottom-tab-item." stringByAppendingString:identifier];
        KSSettingItem *item = ks999_makeNativeSetting(title, key, YES);
        if (![item isKindOfClass:NSClassFromString(@"KSSettingItem")] || ![item.settingKey isEqualToString:key]) return NO;
        BOOL on = [hidden containsObject:identifier];
        item.currentValue = @(on);
        item.firstInCard = prepared.count == 0;
        item.lastInCard = prepared.count + 1 == self.catalog.count;
        item.cardShowsSeparator = !item.lastInCard;
        KSSettingItemCell *cell = ks999_makeNativeSettingCell(item, nil);
        if (![cell isKindOfClass:cellClass] || cell.baseSettingItem != item || cell.superview) return NO;
        UISwitch *toggle = cell.rightSwitch;
        if (![toggle isKindOfClass:UISwitch.class]) return NO;
        for (KS999BottomTabBinding *prior in prepared)
            if (prior.cell == cell || prior.toggle == toggle) return NO;
        CGFloat height = [cell.class cellHeightWithItem:item];
        if (!isfinite(height) || height <= 0) return NO;
        cell.translatesAutoresizingMaskIntoConstraints = NO;
        [cell.heightAnchor constraintEqualToConstant:height].active = YES;
        cell.accessibilityIdentifier = key;
        cell.userInteractionEnabled = YES;
        toggle.accessibilityIdentifier = [key stringByAppendingString:@"-switch"];
        toggle.accessibilityLabel = title;
        toggle.accessibilityHint = @"打开隐藏，关闭显示。";
        [toggle setOn:on animated:NO];
        KS999BottomTabBinding *binding = [KS999BottomTabBinding new];
        binding.cell = cell;
        binding.item = item;
        binding.toggle = toggle;
        binding.entry = entry;
        binding.key = key;
        [prepared addObject:binding];
    }
    self.bindings = prepared;
    for (KS999BottomTabBinding *binding in self.bindings) {
        binding.cell.delegate = self;
        if (binding.cell.delegate != self) return NO;
        [self.rows addArrangedSubview:binding.cell];
    }
    self.rows.hidden = NO;
    return YES;
}

- (BOOL)ks999_bindingAtIndex:(NSUInteger)index ownsSwitch:(UISwitch *)sender {
    if (index >= self.catalog.count || index >= self.bindings.count || index >= self.rows.arrangedSubviews.count) return NO;
    KS999BottomTabBinding *binding = self.bindings[index];
    KSSettingItemCell *cell = binding.cell;
    return sender && binding.toggle == sender && cell.rightSwitch == sender && cell.delegate == self &&
        cell.baseSettingItem == binding.item && cell.superview == self.rows && self.rows.arrangedSubviews[index] == cell &&
        self.catalog[index] == binding.entry && [binding.item.settingKey isEqualToString:binding.key] &&
        [binding.item.title isEqualToString:binding.entry[@"title"]];
}

- (void)ks999_renderCatalog:(NSArray<NSDictionary<NSString *, id> *> *)latest hidden:(NSSet<NSString *> *)hidden {
    if (latest != self.catalog || (latest.count && !self.bindings.count)) {
        [self ks999_retireRows];
        self.catalog = latest;
        if (!latest.count) {
            self.catalogStatus.text = @"暂未读取到底栏功能。可返回快手首页后重试，或直接恢复全部。";
            self.catalogStatus.hidden = NO;
        } else if ([self ks999_buildRowsWithHiddenIDs:hidden]) {
            self.catalogStatus.hidden = YES;
        } else {
            [self ks999_showNativeFailure];
        }
        return;
    }
    // Same catalogue: reconcile the existing controls without moving scroll or focus.
    for (NSUInteger index = 0; index < self.bindings.count; index++) {
        KS999BottomTabBinding *binding = self.bindings[index];
        UISwitch *toggle = binding.toggle;
        if (![self ks999_bindingAtIndex:index ownsSwitch:toggle]) {
            [self ks999_showNativeFailure];
            return;
        }
        BOOL value = [hidden containsObject:binding.entry[@"id"]];
        binding.item.currentValue = @(value);
        if (toggle.isOn != value) [toggle setOn:value animated:NO];
    }
}

- (void)ks999_readAndRender {
    if (self.busy) { self.refreshPending = YES; return; }
    self.busy = YES;
    self.refreshPending = NO;
    @try {
        [self ks999_renderCatalog:ks999_bottomTabCatalog() hidden:ks999_hiddenBottomTabIDs()];
    } @catch (__unused NSException *exception) {
        [self ks999_showNativeFailure];
    } @finally {
        self.busy = NO;
        if (self.refreshPending) [self ks999_scheduleRefresh];
    }
}

// 通知只触发重读，不携带旧行或旧的开关值。转场结束时由 viewDidAppear 再同步。
- (void)ks999_scheduleRefresh {
    self.refreshPending = YES;
    if (self.busy || self.refreshScheduled || !self.pageVisible) return;
    self.refreshScheduled = YES;
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        KS999BottomTabSettingsController *page = weakSelf;
        page.refreshScheduled = NO;
        if (page.refreshPending && [page ks999_canChangeSettings]) [page ks999_readAndRender];
    });
}

- (void)ks999_directoryChanged:(NSNotification *)notification {
    if (NSThread.isMainThread) [self ks999_scheduleRefresh];
}

- (void)settingItemCell:(KSSettingItemCell *)cell didChangeSwitcher:(UISwitch *)sender {
    if (!NSThread.isMainThread || self.busy || !cell || ![sender isKindOfClass:UISwitch.class]) return;
    if (![self ks999_canChangeSettings]) { [self ks999_scheduleRefresh]; return; }
    self.busy = YES;
    @try {
        for (NSUInteger index = 0; index < self.bindings.count; ++index) {
            KS999BottomTabBinding *binding = self.bindings[index];
            if (binding.cell != cell) continue;
            if (![self ks999_bindingAtIndex:index ownsSwitch:sender] || !sender.enabled ||
                sender.window != self.viewIfLoaded.window || ![sender isDescendantOfView:cell]) break;
            BOOL hide = sender.isOn;
            NSString *key = binding.entry[@"id"];
            BOOL saved = ks999_setBottomTabHidden(key, hide, self.catalog);
            BOOL matches = [ks999_hiddenBottomTabIDs() containsObject:key] == hide;
            if (saved && matches) [self ks999_showFeedback:nil];
            else if (self.catalog != ks999_bottomTabCatalog()) [self ks999_showFeedback:@"底栏已更新，请重新选择。"];
            else {
                BOOL last = hide && [binding.entry[@"navigation"] boolValue];
                NSSet *hidden = ks999_hiddenBottomTabIDs();
                for (NSDictionary *row in self.catalog) {
                    if ([row[@"navigation"] boolValue] && ![row[@"id"] isEqualToString:key] &&
                        ![hidden containsObject:row[@"id"]]) last = NO;
                }
                [self ks999_showFeedback:last ? @"至少保留一个可切换页面的入口。" : @"未能保存，请重试或恢复全部。"];
            }
            break;
        }
    } @catch (__unused NSException *exception) {
        [self ks999_showFeedback:@"未能更新底栏，请重试。"];
    } @finally {
        self.busy = NO;
        [self ks999_readAndRender];
    }
}

- (void)ks999_reset:(UIBarButtonItem *)sender {
    if (![self ks999_canChangeSettings] || self.busy || !sender || sender != self.resetItem ||
        self.navigationItem.rightBarButtonItem != sender) return;
    self.busy = YES;
    @try {
        BOOL restored = ks999_resetHiddenBottomTabs() && !ks999_hiddenBottomTabIDs().count;
        [self ks999_showFeedback:restored ? @"已恢复快手默认底栏。" : @"未能恢复，请重试。"];
    } @finally {
        self.busy = NO;
        [self ks999_readAndRender];
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (self.isViewLoaded && [self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection])
        [self ks999_applyAppearance];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self ks999_applyAppearance];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    self.pageVisible = YES;
    if ([self ks999_isVisibleTop]) {
        [self.managedNavigation setNavigationBarHidden:NO animated:NO];
        [self ks999_readAndRender];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    self.pageVisible = NO;
    [super viewWillDisappear:animated];
    UINavigationController *nav = self.managedNavigation;
    UIViewController *owner = self.navigationOwner;
    if (!nav || self.navigationController != nav || (owner && [nav.viewControllers containsObject:owner])) return;
    BOOL previous = self.previousNavigationHidden;
    void (^restore)(void) = ^{
        if ((!owner || ![nav.viewControllers containsObject:owner]) && nav.navigationBarHidden != previous)
            [nav setNavigationBarHidden:previous animated:NO];
    };
    if ([self.transitionCoordinator animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        if (!context.isCancelled) restore();
    }]) return;
    restore();
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
@end

BOOL ks999_openBottomTabSettings(UIViewController *owner, UIColor *background, BOOL previousNavigationHidden) {
    if (!NSThread.isMainThread || ![owner isKindOfClass:UIViewController.class]) return NO;
    UINavigationController *nav = owner.navigationController;
    if (!nav || nav.topViewController != owner || !owner.viewIfLoaded.window ||
        owner.viewIfLoaded.window != nav.viewIfLoaded.window || ![nav.viewControllers containsObject:owner] ||
        nav.transitionCoordinator || owner.transitionCoordinator || nav.presentedViewController ||
        owner.presentedViewController || owner.isBeingPresented || owner.isBeingDismissed ||
        owner.isMovingFromParentViewController) return NO;
    KS999BottomTabSettingsController *page = [KS999BottomTabSettingsController new];
    page.navigationOwner = owner;
    page.managedNavigation = nav;
    page.previousNavigationHidden = previousNavigationHidden;
    page.nativeBackground = background;
    [owner.view endEditing:YES];
    [nav pushViewController:page animated:YES];
    return YES;
}
