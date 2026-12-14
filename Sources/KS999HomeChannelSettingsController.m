#import "KS999HomeChannelSettingsController.h"
#import "KS999HomeChannelDirectory.h"
#import "KS999HomeChannelPreferences.h"
#import "KS999HomeChannelRuntime.h"
#import "KS999NativeFactory.h"
#import "KS999SettingsController.h"
#import <objc/message.h>
#import <math.h>

@class KS999HomeChannelRetryGesture;

@interface KS999HomeChannelBinding : NSObject
@property (nonatomic, weak) KS999HomeChannelSettingsController *owner;
@property (nonatomic, weak) UIStackView *container;
@property (nonatomic, strong) KSSettingItemCell *cell;
@property (nonatomic, weak) UISwitch *toggle;
@property (nonatomic, strong) KSSettingItem *item;
@property (nonatomic, copy) NSString *channelID;
@property (nonatomic) NSUInteger channelIndex;
@property (nonatomic) NSUInteger generation;
@property (nonatomic) BOOL sortBinding;
@property (nonatomic, strong) KS999HomeChannelRetryGesture *retryGesture;
@end
@implementation KS999HomeChannelBinding
@end

@interface KS999HomeChannelRetryGesture : UITapGestureRecognizer
@property (nonatomic, weak) KS999HomeChannelSettingsController *bindingOwner;
@property (nonatomic, weak) KS999HomeChannelBinding *binding;
@property (nonatomic) NSUInteger bindingGeneration;
@end
@implementation KS999HomeChannelRetryGesture
@end

@interface KS999HomeChannelRetryRow : UIControl
@property (nonatomic, strong) KSSettingItemCell *nativeCell;
@property (nonatomic, copy) BOOL (^activate)(void);
@end
@implementation KS999HomeChannelRetryRow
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

static UIView *KS999HomeChannelHeading(NSString *text) {
    UILabel *label = ks999_makeSettingsGroupTitle(text);
    UIStackView *wrapper = [[UIStackView alloc] initWithArrangedSubviews:@[label]];
    wrapper.axis = UILayoutConstraintAxisVertical;
    wrapper.layoutMarginsRelativeArrangement = YES;
    wrapper.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, 16, 8, 16);
    return wrapper;
}

static UILabel *KS999HomeChannelFooter(NSString *text) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.numberOfLines = 0;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = UIColor.secondaryLabelColor;
    label.accessibilityTraits |= UIAccessibilityTraitStaticText;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    return label;
}

@interface KS999HomeChannelSettingsController ()
@property (nonatomic, strong) UIColor *nativeBackground;
@property (nonatomic, weak) UIViewController *navigationOwner;
@property (nonatomic, weak) UINavigationController *managedNavigation;
@property (nonatomic) BOOL previousNavigationHidden;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *channelCard;
@property (nonatomic, strong) UIStackView *sortCard;
@property (nonatomic, copy) NSArray<NSDictionary<NSString *, id> *> *catalog;
@property (nonatomic, copy) NSArray<KS999HomeChannelBinding *> *channelBindings;
@property (nonatomic, strong) KS999HomeChannelBinding *sortBinding;
@property (nonatomic, strong) KS999HomeChannelRetryRow *retryRow;
@property (nonatomic, strong) UILabel *channelFailureLabel;
@property (nonatomic, strong) UILabel *sortFailureLabel;
@property (nonatomic) BOOL catalogConfirmed;
@property (nonatomic) BOOL nativeRowsAvailable;
@property (nonatomic) BOOL busy;
@property (nonatomic) BOOL refreshing;
@property (nonatomic, strong) NSMapTable<KSSettingItemCell *, KS999HomeChannelBinding *> *bindings;
@property (nonatomic) BOOL bindingsInvalidated;
@property (nonatomic) BOOL pageVisible;
@property (nonatomic) NSUInteger bindingGeneration;
- (void)ks999_updateCatalogFromSnapshot;
- (void)ks999_requestCatalogIfNeeded;
- (void)ks999_resumeAfterTransition:(id<UIViewControllerTransitionCoordinator>)transition;
- (void)ks999_finishAppearance;
- (void)ks999_syncVisibleSwitches;
- (void)ks999_readBack;
- (void)ks999_rebuildRows;
- (void)ks999_buildNativeRows;
- (void)ks999_channelRowTapped:(KS999HomeChannelRetryGesture *)gesture;
- (void)ks999_switchChanged:(KSSettingItemCell *)cell sender:(UISwitch *)sender;
@end

@implementation KS999HomeChannelSettingsController
- (void)ks999_applyPageAppearance {
    UIColor *background = self.nativeBackground ?: UIColor.systemGroupedBackgroundColor;
    UIColor *resolved = [background resolvedColorWithTraitCollection:self.traitCollection];
    if (!resolved || CGColorGetAlpha(resolved.CGColor) < 1) background = UIColor.systemGroupedBackgroundColor;
    self.view.backgroundColor = background;
    self.view.opaque = YES;
    self.scrollView.backgroundColor = background;
    self.scrollView.opaque = YES;
    UINavigationBarAppearance *appearance = [self.navigationController.navigationBar.standardAppearance copy];
    if (!appearance) appearance = [UINavigationBarAppearance new];
    [appearance configureWithOpaqueBackground];
    appearance.backgroundColor = background;
    appearance.shadowColor = UIColor.clearColor;
    self.navigationItem.standardAppearance = appearance;
    self.navigationItem.scrollEdgeAppearance = appearance;
    self.navigationItem.compactAppearance = appearance;
    SEL compactScrollEdge = NSSelectorFromString(@"setCompactScrollEdgeAppearance:");
    if ([self.navigationItem respondsToSelector:compactScrollEdge])
        ((void (*)(id, SEL, UINavigationBarAppearance *))objc_msgSend)(self.navigationItem, compactScrollEdge, appearance);
}
- (void)ks999_updateRetryPrompt {
    NSString *prompt = nil;
    if (!self.nativeRowsAvailable) prompt = @"频道暂不可用，请返回后重试";
    else if (self.catalog.count && !self.catalogConfirmed) prompt = @"频道尚未确认，轻点任一频道行重试";
    if (![self.navigationItem.prompt isEqualToString:prompt]) self.navigationItem.prompt = prompt;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"首页频道";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.edgesForExtendedLayout = UIRectEdgeAll;
    self.extendedLayoutIncludesOpaqueBars = YES;

    UIScrollView *scroll = [UIScrollView new];
    self.scrollView = scroll;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    scroll.alwaysBounceVertical = YES;
    [self.view addSubview:scroll];

    UIStackView *channels = [UIStackView new];
    channels.axis = UILayoutConstraintAxisVertical;
    channels.spacing = 0;
    self.channelCard = channels;
    UIStackView *sort = [UIStackView new];
    sort.axis = UILayoutConstraintAxisVertical;
    sort.spacing = 0;
    self.sortCard = sort;

    UIStackView *channelSection = [[UIStackView alloc] initWithArrangedSubviews:@[
        KS999HomeChannelHeading(@"首页频道"), channels,
        KS999HomeChannelFooter(@"打开开关可隐藏频道。请至少保留一个频道。")
    ]];
    channelSection.axis = UILayoutConstraintAxisVertical;
    channelSection.spacing = 0;
    UIStackView *sortSection = [[UIStackView alloc] initWithArrangedSubviews:@[
        KS999HomeChannelHeading(@"排序按钮"), sort,
        KS999HomeChannelFooter(@"排序按钮独立设置，不改变频道选择。")
    ]];
    sortSection.axis = UILayoutConstraintAxisVertical;
    sortSection.spacing = 0;
    UIView *sectionGap = [UIView new];
    [sectionGap.heightAnchor constraintEqualToConstant:16].active = YES;
    UIStackView *group = [[UIStackView alloc] initWithArrangedSubviews:@[channelSection, sectionGap, sortSection]];
    group.axis = UILayoutConstraintAxisVertical;
    group.spacing = 0;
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
    self.catalog = ks999_homeChannelCatalog() ?: @[];
    self.catalogConfirmed = self.catalog.count && ks999_homeChannelCatalogIsConfirmed();
    self.channelBindings = @[];
    self.bindings = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality
                                         valueOptions:NSPointerFunctionsWeakMemory];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(ks999_preferencesChanged:)
        name:KS999HomeChannelPreferencesDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(ks999_catalogChanged:)
        name:KS999HomeChannelCatalogDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(ks999_catalogActive:)
        name:UIApplicationDidBecomeActiveNotification object:nil];
    [self ks999_rebuildRows];
    [self ks999_updateRetryPrompt];
    [self ks999_applyPageAppearance];
}
- (BOOL)ks999_isCurrentPage {
    UINavigationController *navigation = self.managedNavigation;
    return NSThread.isMainThread && UIApplication.sharedApplication.applicationState == UIApplicationStateActive &&
        navigation && self.navigationController == navigation && navigation.topViewController == self &&
        self.viewIfLoaded.window && self.viewIfLoaded.window == navigation.viewIfLoaded.window &&
        [navigation.viewControllers containsObject:self] && !navigation.transitionCoordinator &&
        !self.transitionCoordinator && !navigation.presentedViewController && !self.presentedViewController &&
        !self.isBeingPresented && !self.isBeingDismissed && !self.isMovingFromParentViewController;
}
- (void)ks999_removeRenderedRows {
    [self.bindings removeAllObjects];
    for (KS999HomeChannelBinding *binding in self.channelBindings) {
        KSSettingItemCell *cell = binding.cell;
        binding.owner = nil;
        @try { cell.delegate = nil; }
        @catch (__unused NSException *exception) { /* Already revoked in the map. */ }
        binding.toggle.enabled = NO;
        if (binding.retryGesture) {
            [cell removeGestureRecognizer:binding.retryGesture];
            binding.retryGesture.bindingOwner = nil;
            binding.retryGesture.binding = nil;
        }
        [self.channelCard removeArrangedSubview:cell];
        [cell removeFromSuperview];
    }
    if (self.retryRow) {
        [self.channelCard removeArrangedSubview:self.retryRow];
        [self.retryRow removeFromSuperview];
        self.retryRow.activate = nil;
        self.retryRow = nil;
    }
    if (self.sortBinding) {
        self.sortBinding.owner = nil;
        @try { self.sortBinding.cell.delegate = nil; }
        @catch (__unused NSException *exception) { /* Already revoked in the map. */ }
        self.sortBinding.toggle.enabled = NO;
        [self.sortCard removeArrangedSubview:self.sortBinding.cell];
        [self.sortBinding.cell removeFromSuperview];
        self.sortBinding = nil;
    }
    if (self.channelFailureLabel) {
        [self.channelCard removeArrangedSubview:self.channelFailureLabel];
        [self.channelFailureLabel removeFromSuperview];
        self.channelFailureLabel = nil;
    }
    if (self.sortFailureLabel) {
        [self.sortCard removeArrangedSubview:self.sortFailureLabel];
        [self.sortFailureLabel removeFromSuperview];
        self.sortFailureLabel = nil;
    }
    self.channelBindings = @[];
}
- (void)ks999_invalidateBindings {
    self.bindingGeneration += 1;
    self.bindingsInvalidated = YES;
    [self.bindings removeAllObjects];
}
- (UILabel *)ks999_failureLabel:(NSString *)text identifier:(NSString *)identifier {
    UILabel *label = KS999HomeChannelFooter(text);
    label.textColor = UIColor.systemRedColor;
    label.accessibilityIdentifier = identifier;
    label.accessibilityTraits |= UIAccessibilityTraitStaticText;
    label.layoutMargins = UIEdgeInsetsMake(8, 16, 8, 16);
    return label;
}
- (void)ks999_showNativeRowFailure {
    [self ks999_invalidateBindings];
    [self ks999_removeRenderedRows];
    self.nativeRowsAvailable = NO;
    NSUInteger count = self.catalog.count;
    NSString *message = [NSString stringWithFormat:
        @"暂时无法显示 %lu 个频道，请返回后重试。",
        (unsigned long)count];
    self.channelFailureLabel = [self ks999_failureLabel:message
        identifier:@"com.ygxmm.ks999.home-channel-native-row-error"];
    self.sortFailureLabel = [self ks999_failureLabel:@"排序设置行暂不可用，请返回后重试。"
        identifier:@"com.ygxmm.ks999.home-channel-sort-native-row-error"];
    [self.channelCard addArrangedSubview:self.channelFailureLabel];
    [self.sortCard addArrangedSubview:self.sortFailureLabel];
    [self ks999_updateRetryPrompt];
}
- (KS999HomeChannelBinding *)ks999_makeBindingWithTitle:(NSString *)title
                                                    key:(NSString *)key
                                              channelID:(NSString *)identifier
                                                  index:(NSUInteger)index
                                                   sort:(BOOL)sort {
    KSSettingItem *item = ks999_makeNativeSetting(title, key, YES);
    if (![item isKindOfClass:NSClassFromString(@"KSSettingItem")]) return nil;
    BOOL on = sort ? ks999_isHomeChannelSortHidden() : ks999_isHomeChannelHidden(identifier);
    item.currentValue = @(on);
    item.firstInCard = sort || index == 0;
    item.lastInCard = sort || index + 1 == self.catalog.count;
    item.cardShowsSeparator = !sort && index + 1 < self.catalog.count;
    KSSettingItemCell *cell = ks999_makeNativeSettingCell(item, nil);
    if (![cell isKindOfClass:NSClassFromString(@"KSSettingItemCell")] ||
        cell.baseSettingItem != item || ![cell.rightSwitch isKindOfClass:UISwitch.class]) return nil;
    CGFloat height = [cell.class cellHeightWithItem:item];
    if (!isfinite(height) || height <= 0) return nil;
    cell.translatesAutoresizingMaskIntoConstraints = NO;
    [cell.heightAnchor constraintEqualToConstant:height].active = YES;
    cell.accessibilityIdentifier = sort ? @"com.ygxmm.ks999.home-channel-sort-row" :
        [@"com.ygxmm.ks999.home-channel-row." stringByAppendingString:identifier];
    cell.rightSwitch.accessibilityIdentifier = sort ? @"com.ygxmm.ks999.home-channel-sort-switch" :
        [@"com.ygxmm.ks999.home-channel-switch." stringByAppendingString:identifier];
    cell.rightSwitch.accessibilityLabel = title;
    cell.rightSwitch.accessibilityHint = sort ? @"打开后隐藏排序按钮，频道选择不变。" :
        @"开启隐藏此首页频道，关闭表示保留。至少保留一个频道。";
    [cell.rightSwitch setOn:on animated:NO];
    cell.rightSwitch.enabled = sort || self.catalogConfirmed;

    KS999HomeChannelBinding *binding = [KS999HomeChannelBinding new];
    binding.owner = self;
    binding.cell = cell;
    binding.toggle = cell.rightSwitch;
    binding.item = item;
    binding.channelID = identifier;
    binding.channelIndex = index;
    binding.sortBinding = sort;
    if (!sort) {
        KS999HomeChannelRetryGesture *gesture = [KS999HomeChannelRetryGesture new];
        gesture.bindingOwner = self;
        gesture.binding = binding;
        gesture.cancelsTouchesInView = NO;
        gesture.enabled = !self.catalogConfirmed;
        [gesture addTarget:self action:@selector(ks999_channelRowTapped:)];
        binding.retryGesture = gesture;
    }
    return binding;
}
- (KS999HomeChannelRetryRow *)ks999_makeEmptyRetryRow {
    KSSettingItem *item = ks999_makeNativeSetting(@"暂未读取到首页频道，点此重试",
        @"com.ygxmm.ks999.home-channel-catalog-retry", NO);
    if (![item isKindOfClass:NSClassFromString(@"KSSettingItem")]) return nil;
    item.settingItemType = 2;
    item.indicatorImage = [UIImage systemImageNamed:@"arrow.clockwise"];
    item.firstInCard = YES;
    item.lastInCard = YES;
    item.cardShowsSeparator = NO;
    KSSettingItemCell *cell = ks999_makeNativeSettingCell(item, nil);
    if (![cell isKindOfClass:NSClassFromString(@"KSSettingItemCell")] || cell.baseSettingItem != item) return nil;
    CGFloat height = [cell.class cellHeightWithItem:item];
    if (!isfinite(height) || height <= 0) return nil;
    KS999HomeChannelRetryRow *row = [KS999HomeChannelRetryRow new];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    row.nativeCell = cell;
    row.isAccessibilityElement = YES;
    row.accessibilityIdentifier = @"com.ygxmm.ks999.home-channel-empty-retry";
    row.accessibilityLabel = item.title;
    row.accessibilityHint = @"重新读取首页频道目录。";
    row.accessibilityTraits = UIAccessibilityTraitButton;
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
    __weak typeof(self) weakSelf = self;
    __weak KS999HomeChannelRetryRow *weakRow = row;
    row.activate = ^BOOL {
        KS999HomeChannelSettingsController *page = weakSelf;
        KS999HomeChannelRetryRow *retry = weakRow;
        if (!page || retry != page.retryRow || ![page ks999_isCurrentPage] ||
            retry.window != page.viewIfLoaded.window || ![retry isDescendantOfView:page.channelCard] ||
            ks999_homeChannelCatalogIsConfirmed()) return NO;
        [page ks999_requestCatalogIfNeeded];
        return YES;
    };
    [row addTarget:row action:@selector(ks999_handleTap) forControlEvents:UIControlEventTouchUpInside];
    return row;
}
- (void)ks999_rebuildRows {
    if (self.refreshing || !NSThread.isMainThread) return;
    self.refreshing = YES;
    @try { [self ks999_buildNativeRows]; }
    @catch (__unused NSException *exception) { [self ks999_showNativeRowFailure]; }
    @finally { self.refreshing = NO; }
}
- (void)ks999_buildNativeRows {
    if (!NSThread.isMainThread || !self.isViewLoaded || !self.channelCard || !self.sortCard) return;
    if (!ks999_nativeSettingRowABI()) {
        [self ks999_showNativeRowFailure];
        return;
    }
    NSMutableArray<KS999HomeChannelBinding *> *newBindings = [NSMutableArray arrayWithCapacity:self.catalog.count];
    KS999HomeChannelBinding *newSortBinding = nil;
    KS999HomeChannelRetryRow *newRetryRow = nil;
    BOOL complete = YES;
    @try {
        for (NSUInteger index = 0; index < self.catalog.count; index++) {
            id raw = self.catalog[index];
            if (![raw isKindOfClass:NSDictionary.class]) { complete = NO; break; }
            id rawIdentifier = raw[@"id"];
            id rawTitle = raw[@"title"];
            if (![rawIdentifier isKindOfClass:NSString.class] || ![rawIdentifier length] ||
                ![rawTitle isKindOfClass:NSString.class] || ![rawTitle length]) { complete = NO; break; }
            NSString *identifier = [rawIdentifier copy];
            for (KS999HomeChannelBinding *prior in newBindings)
                if ([prior.channelID isEqualToString:identifier]) { complete = NO; break; }
            if (!complete) break;
            NSString *title = [@"隐藏" stringByAppendingString:rawTitle];
            NSString *key = [@"com.ygxmm.ks999.home-channel." stringByAppendingString:identifier];
            KS999HomeChannelBinding *binding = [self ks999_makeBindingWithTitle:title key:key
                channelID:identifier index:index sort:NO];
            if (!binding) { complete = NO; break; }
            [newBindings addObject:binding];
        }
        if (complete && self.catalog.count == 0) newRetryRow = [self ks999_makeEmptyRetryRow];
        if (complete && self.catalog.count == 0 && !newRetryRow) complete = NO;
        if (complete) newSortBinding = [self ks999_makeBindingWithTitle:@"隐藏频道排序按钮"
            key:@"com.ygxmm.ks999.home-channel-sort-hidden" channelID:nil index:0 sort:YES];
        if (!newSortBinding) complete = NO;
    } @catch (__unused NSException *exception) {
        complete = NO;
    }
    if (!complete || newBindings.count != self.catalog.count || !newSortBinding) {
        [self ks999_showNativeRowFailure];
        return;
    }

    [self ks999_invalidateBindings];
    [self ks999_removeRenderedRows];
    self.channelBindings = [newBindings copy];
    self.sortBinding = newSortBinding;
    self.retryRow = newRetryRow;
    for (KS999HomeChannelBinding *binding in newBindings) {
        binding.generation = self.bindingGeneration;
        binding.container = self.channelCard;
        binding.retryGesture.bindingGeneration = self.bindingGeneration;
        [self.bindings setObject:binding forKey:binding.cell];
        binding.cell.delegate = self;
        [binding.cell addGestureRecognizer:binding.retryGesture];
        [self.channelCard addArrangedSubview:binding.cell];
    }
    newSortBinding.generation = self.bindingGeneration;
    newSortBinding.container = self.sortCard;
    [self.bindings setObject:newSortBinding forKey:newSortBinding.cell];
    newSortBinding.cell.delegate = self;
    [self.sortCard addArrangedSubview:newSortBinding.cell];
    if (newRetryRow) [self.channelCard addArrangedSubview:newRetryRow];
    self.nativeRowsAvailable = YES;
    self.bindingsInvalidated = NO;
    [self ks999_updateRetryPrompt];
}
- (BOOL)ks999_binding:(KS999HomeChannelBinding *)binding matchesCell:(KSSettingItemCell *)cell
               sender:(UISwitch *)sender {
    if (!binding || binding.toggle != sender || binding.owner != self || binding.generation != self.bindingGeneration ||
        !self.nativeRowsAvailable || binding.cell != cell || !binding.container ||
        binding.cell.delegate != self || binding.cell.baseSettingItem != binding.item ||
        binding.cell.rightSwitch != sender || !sender.enabled ||
        !cell.window || cell.window != self.viewIfLoaded.window || sender.window != cell.window ||
        cell.superview != binding.container || ![cell isDescendantOfView:self.scrollView] ||
        ![binding.container isDescendantOfView:self.scrollView]) return NO;
    if (binding.sortBinding)
        return binding == self.sortBinding && binding.container == self.sortCard && !binding.channelID &&
            [binding.item.settingKey isEqualToString:@"com.ygxmm.ks999.home-channel-sort-hidden"];
    if (binding.channelIndex >= self.channelBindings.count || self.channelBindings[binding.channelIndex] != binding ||
        binding.container != self.channelCard ||
        ![binding.channelID isKindOfClass:NSString.class] || !binding.channelID.length ||
        binding.channelIndex >= self.catalog.count) return NO;
    NSDictionary *entry = self.catalog[binding.channelIndex];
    NSString *expectedKey = [@"com.ygxmm.ks999.home-channel." stringByAppendingString:binding.channelID];
    return [entry isKindOfClass:NSDictionary.class] && [entry[@"id"] isEqualToString:binding.channelID] &&
        [binding.item.settingKey isEqualToString:expectedKey];
}
- (void)ks999_syncVisibleSwitches {
    if (self.refreshing || self.bindingsInvalidated || !self.pageVisible || ![self ks999_isCurrentPage] || !self.nativeRowsAvailable) return;
    self.refreshing = YES;
    @try { [self ks999_readBack]; }
    @catch (__unused NSException *exception) { [self ks999_showNativeRowFailure]; }
    @finally { self.refreshing = NO; }
}
- (void)ks999_readBack {
    NSArray<NSDictionary<NSString *, id> *> *snapshot = ks999_homeChannelCatalog() ?: @[];
    BOOL confirmed = self.catalogConfirmed && [snapshot isEqualToArray:self.catalog] &&
        ks999_homeChannelCatalogIsConfirmed();
    for (KS999HomeChannelBinding *binding in self.channelBindings) {
        KSSettingItemCell *cell = binding.cell;
        if (!cell || binding.owner != self || binding.generation != self.bindingGeneration ||
            binding.container != self.channelCard || cell.delegate != self ||
            cell.baseSettingItem != binding.item || cell.superview != self.channelCard ||
            cell.window != self.viewIfLoaded.window ||
            ![cell isDescendantOfView:self.scrollView] || binding.channelIndex >= self.catalog.count) continue;
        NSDictionary *entry = self.catalog[binding.channelIndex];
        if (![entry isKindOfClass:NSDictionary.class] || ![entry[@"id"] isEqualToString:binding.channelID] ||
            ![cell.rightSwitch isKindOfClass:UISwitch.class]) continue;
        if (cell.rightSwitch != binding.toggle) continue;
        binding.retryGesture.enabled = !confirmed;
        BOOL value = ks999_isHomeChannelHidden(binding.channelID);
        binding.item.currentValue = @(value);
        [cell.rightSwitch setOn:value animated:NO];
        cell.rightSwitch.enabled = confirmed;
    }
    KS999HomeChannelBinding *sort = self.sortBinding;
    KSSettingItemCell *sortCell = sort.cell;
    if (sort && sort.owner == self && sort.generation == self.bindingGeneration &&
        sort.container == self.sortCard && sortCell.rightSwitch == sort.toggle && sortCell.delegate == self && sortCell.baseSettingItem == sort.item &&
        sortCell.superview == self.sortCard && sortCell.window == self.viewIfLoaded.window &&
        [sortCell isDescendantOfView:self.scrollView] && [sortCell.rightSwitch isKindOfClass:UISwitch.class]) {
        BOOL value = ks999_isHomeChannelSortHidden();
        sort.item.currentValue = @(value);
        [sortCell.rightSwitch setOn:value animated:NO];
        sortCell.rightSwitch.enabled = YES;
    }
}
- (void)ks999_updateCatalogFromSnapshot {
    // Keep the current card intact during navigation or interactive cancellation.
    if (!self.pageVisible || ![self ks999_isCurrentPage]) return;
    NSArray<NSDictionary<NSString *, id> *> *latest = ks999_homeChannelCatalog();
    self.catalogConfirmed = latest.count && ks999_homeChannelCatalogIsConfirmed();
    if (latest.count && ![latest isEqualToArray:self.catalog]) {
        self.catalog = latest;
        self.bindingsInvalidated = YES;
    }
    if (self.bindingsInvalidated) [self ks999_rebuildRows];
    // An unchanged list can become confirmed or lose confirmation.
    [self ks999_updateRetryPrompt];
    [self ks999_syncVisibleSwitches];
}
- (void)ks999_catalogChanged:(NSNotification *)notification {
    // A size transition can end without another appearance callback.
    id<UIViewControllerTransitionCoordinator> transition = self.transitionCoordinator ?: self.managedNavigation.transitionCoordinator;
    if (self.pageVisible && transition) {
        [self ks999_resumeAfterTransition:transition];
        return;
    }
    [self ks999_updateCatalogFromSnapshot];
}
- (void)ks999_requestCatalogIfNeeded {
    if (self.pageVisible && [self ks999_isCurrentPage] && !ks999_homeChannelCatalogIsConfirmed())
        ks999_requestHomeChannelCatalog();
}
- (void)ks999_catalogActive:(NSNotification *)notification {
    if (![self ks999_isCurrentPage]) return;
    if (!self.pageVisible) { [self ks999_finishAppearance]; return; }
    [self ks999_updateCatalogFromSnapshot];
    [self ks999_requestCatalogIfNeeded];
}
- (void)ks999_preferencesChanged:(NSNotification *)notification {
    if (![notification.name isEqualToString:KS999HomeChannelPreferencesDidChangeNotification]) return;
    if (!NSThread.isMainThread) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf ks999_syncVisibleSwitches]; });
        return;
    }
    [self ks999_syncVisibleSwitches];
}
- (void)ks999_resumeAfterTransition:(id<UIViewControllerTransitionCoordinator>)transition {
    if ([self ks999_isCurrentPage]) {
        [self ks999_finishAppearance];
        return;
    }
    transition = transition ?: self.transitionCoordinator ?: self.managedNavigation.transitionCoordinator;
    NSUInteger generation = self.bindingGeneration;
    __weak typeof(self) weakSelf = self;
    void (^resume)(void) = ^{
        // UIKit can still expose the coordinator inside its completion callback.
        dispatch_async(dispatch_get_main_queue(), ^{
            KS999HomeChannelSettingsController *page = weakSelf;
            if (page && page.bindingGeneration == generation) [page ks999_finishAppearance];
        });
    };
    if (![transition animateAlongsideTransition:nil completion:^(__unused id<UIViewControllerTransitionCoordinatorContext> context) {
        resume();
    }]) resume();
}
- (void)ks999_showFailure:(NSString *)message {
    if (![self ks999_isCurrentPage]) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"未保存"
        message:message preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    __weak UIAlertController *weakAlert = alert;
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        // Alerts may cover the page without triggering another viewDidAppear.
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf ks999_resumeAfterTransition:weakAlert.transitionCoordinator];
        });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)ks999_channelRowTapped:(KS999HomeChannelRetryGesture *)gesture {
    if (!NSThread.isMainThread || !self.pageVisible || ![self ks999_isCurrentPage] ||
        gesture.state != UIGestureRecognizerStateEnded || gesture.bindingOwner != self ||
        gesture.bindingGeneration != self.bindingGeneration || ks999_homeChannelCatalogIsConfirmed()) return;
    KS999HomeChannelBinding *binding = gesture.binding;
    if (!binding || binding.owner != self || binding.retryGesture != gesture || binding.sortBinding ||
        binding.generation != self.bindingGeneration || gesture.view != binding.cell ||
        binding.cell.window != self.viewIfLoaded.window || binding.cell.superview != self.channelCard ||
        [self.bindings objectForKey:binding.cell] != binding) return;
    [self ks999_requestCatalogIfNeeded];
}
- (void)settingItemCell:(KSSettingItemCell *)cell didChangeSwitcher:(UISwitch *)sender {
    if (!NSThread.isMainThread || self.busy || self.refreshing || self.bindingsInvalidated || !self.pageVisible || ![self ks999_isCurrentPage] ||
        ![cell isKindOfClass:NSClassFromString(@"KSSettingItemCell")] ||
        ![sender isKindOfClass:UISwitch.class]) return;
    self.busy = YES;
    @try {
        [self ks999_switchChanged:cell sender:sender];
    } @catch (__unused NSException *exception) {
        [self ks999_showNativeRowFailure];
    } @finally { self.busy = NO; }
}
- (void)ks999_switchChanged:(KSSettingItemCell *)cell sender:(UISwitch *)sender {
    KS999HomeChannelBinding *binding = [self.bindings objectForKey:cell];
    if (![self ks999_binding:binding matchesCell:cell sender:sender]) return;
    BOOL desired = sender.isOn;
    if (binding.sortBinding) {
        if (ks999_isHomeChannelSortHidden() != desired) ks999_setHomeChannelSortHidden(desired);
        [self ks999_syncVisibleSwitches];
        return;
    }
    NSString *identifier = binding.channelID;
    NSArray *latest = ks999_homeChannelCatalog();
    if (!self.catalogConfirmed || ![latest isEqualToArray:self.catalog] || !ks999_homeChannelCatalogIsConfirmed()) {
        [self ks999_syncVisibleSwitches];
        [self ks999_updateCatalogFromSnapshot];
        [self ks999_showFailure:@"频道目录已变化或尚未确认，原设置未改变。请确认后重试。"];
        return;
    }
    BOOL saved = ks999_isHomeChannelHidden(identifier) == desired || ks999_setHomeChannelHidden(identifier, desired);
    [self ks999_syncVisibleSwitches];
    if (!saved) [self ks999_showFailure:@"至少保留一个频道。请确认频道目录后重试。"];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (self.isViewLoaded && [self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection])
        [self ks999_applyPageAppearance];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self ks999_applyPageAppearance];
    // Seed before presentation. Wait for a completed transition before rebinding.
    [self ks999_updateCatalogFromSnapshot];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
}
- (void)ks999_finishAppearance {
    if (![self ks999_isCurrentPage]) return;
    BOOL firstDisplay = !self.pageVisible;
    self.pageVisible = YES;
    [self ks999_updateCatalogFromSnapshot];
    if (firstDisplay) [self ks999_requestCatalogIfNeeded];
    [self.navigationController setNavigationBarHidden:NO animated:NO];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    UINavigationController *navigation = self.managedNavigation;
    if (self.navigationController != navigation || navigation.topViewController != self || !self.view.window) return;
    [self ks999_resumeAfterTransition:self.transitionCoordinator];
}
- (void)viewWillDisappear:(BOOL)animated {
    self.pageVisible = NO;
    [super viewWillDisappear:animated];
    [self ks999_invalidateBindings];
    UINavigationController *navigation = self.managedNavigation;
    UIViewController *owner = self.navigationOwner;
    if (!navigation || self.navigationController != navigation ||
        (owner && [navigation.viewControllers containsObject:owner])) return;
    const BOOL previousHidden = self.previousNavigationHidden;
    void (^finish)(void) = ^{
        if ((!owner || ![navigation.viewControllers containsObject:owner]) && navigation.navigationBarHidden != previousHidden)
            [navigation setNavigationBarHidden:previousHidden animated:NO];
    };
    id<UIViewControllerTransitionCoordinator> transition = self.transitionCoordinator;
    if (transition && [transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        if (!context.isCancelled) finish();
    }]) return;
    finish();
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
@end

BOOL ks999_openHomeChannelSettings(UIViewController *owner, UIColor *background, BOOL previousNavigationHidden) {
    if (!NSThread.isMainThread || ![owner isKindOfClass:UIViewController.class]) return NO;
    UINavigationController *navigation = owner.navigationController;
    if (!navigation || navigation.topViewController != owner || !owner.viewIfLoaded.window ||
        owner.viewIfLoaded.window != navigation.viewIfLoaded.window ||
        ![navigation.viewControllers containsObject:owner] || navigation.transitionCoordinator || owner.transitionCoordinator ||
        navigation.presentedViewController || owner.presentedViewController || owner.isBeingPresented ||
        owner.isBeingDismissed || owner.isMovingFromParentViewController) return NO;
    KS999HomeChannelSettingsController *page = [KS999HomeChannelSettingsController new];
    page.nativeBackground = background;
    page.navigationOwner = owner;
    page.managedNavigation = navigation;
    page.previousNavigationHidden = previousNavigationHidden;
    [owner.view endEditing:YES];
    [navigation pushViewController:page animated:YES];
    return YES;
}
