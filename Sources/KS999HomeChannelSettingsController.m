#import "KS999HomeChannelSettingsController.h"
#import "KS999HomeChannelPreferences.h"
#import <objc/message.h>

@class KS999HomeChannelCell;
// A new switch is installed for EVERY binding. A queued event from a discarded
// switch cannot acquire the next channel's identity when the cell is reused.
@interface KS999HomeChannelSwitch : UISwitch
@property (nonatomic, weak) KS999HomeChannelSettingsController *bindingOwner;
@property (nonatomic, weak) KS999HomeChannelCell *bindingCell;
@property (nonatomic, copy) NSString *channelID;
@property (nonatomic) BOOL sortBinding;
@property (nonatomic) NSUInteger bindingGeneration;
@end
@implementation KS999HomeChannelSwitch
@end

@interface KS999HomeChannelCell : UITableViewCell
@property (nonatomic, copy) NSString *channelID;
@property (nonatomic) BOOL sortBinding;
@property (nonatomic) NSUInteger bindingGeneration;
- (void)ks999_clearBinding;
@end
@implementation KS999HomeChannelCell
- (void)ks999_clearBinding {
    if ([self.accessoryView isKindOfClass:KS999HomeChannelSwitch.class]) {
        KS999HomeChannelSwitch *old = (KS999HomeChannelSwitch *)self.accessoryView;
        [old removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
        old.bindingOwner = nil;
        old.bindingCell = nil;
        old.enabled = NO;
    }
    self.accessoryView = nil;
    self.channelID = nil;
    self.sortBinding = NO;
    self.bindingGeneration = 0;
}
- (void)prepareForReuse {
    [super prepareForReuse];
    [self ks999_clearBinding];
}
@end

@interface KS999HomeChannelSettingsController ()
@property (nonatomic, strong) UIColor *nativeBackground;
@property (nonatomic, weak) UIViewController *navigationOwner;
@property (nonatomic, weak) UINavigationController *managedNavigation;
@property (nonatomic) BOOL previousNavigationHidden;
@property (nonatomic, copy) NSArray<NSDictionary<NSString *, id> *> *catalog;
@property (nonatomic) NSUInteger bindingGeneration;
- (void)ks999_switchChanged:(KS999HomeChannelSwitch *)sender;
@property(nonatomic, assign) BOOL catalogVisible;
@property(nonatomic, assign) NSUInteger catalogAttempt;
- (void)ks999_refresh;
@end

@implementation KS999HomeChannelSettingsController
- (instancetype)init {
    return [super initWithStyle:UITableViewStyleInsetGrouped];
}
- (void)ks999_applyPageAppearance {
    UIColor *background = self.nativeBackground ?: UIColor.systemGroupedBackgroundColor;
    UIColor *resolved = [background resolvedColorWithTraitCollection:self.traitCollection];
    if (!resolved || CGColorGetAlpha(resolved.CGColor) < 1) background = UIColor.systemGroupedBackgroundColor;
    self.view.backgroundColor = background;
    self.view.opaque = YES;
    self.tableView.backgroundColor = background;
    self.tableView.opaque = YES;
    // Item-local appearances only: never mutate the host navigation bar.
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
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"自定义隐藏";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 52;
    [self.tableView registerClass:KS999HomeChannelCell.class forCellReuseIdentifier:@"KS999HomeChannelCell"];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(ks999_preferencesChanged:)
        name:KS999HomeChannelPreferencesDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(ks999_catalogActive:)
        name:UIApplicationDidBecomeActiveNotification object:nil];
    [self ks999_applyPageAppearance];
}
- (BOOL)ks999_isCurrentPage {
    UINavigationController *navigation = self.managedNavigation;
    return NSThread.isMainThread && navigation && self.navigationController == navigation &&
        navigation.topViewController == self && self.viewIfLoaded.window &&
        self.viewIfLoaded.window == navigation.viewIfLoaded.window &&
        [navigation.viewControllers containsObject:self] &&
        !navigation.transitionCoordinator && !self.transitionCoordinator &&
        !navigation.presentedViewController && !self.presentedViewController &&
        !self.isBeingPresented && !self.isBeingDismissed && !self.isMovingFromParentViewController;
}
- (void)ks999_invalidateBindings {
    self.bindingGeneration += 1;
    for (UITableViewCell *cell in self.tableView.visibleCells)
        if ([cell isKindOfClass:KS999HomeChannelCell.class])
            [(KS999HomeChannelCell *)cell ks999_clearBinding];
}
- (void)ks999_refresh {
    if (!NSThread.isMainThread || !self.isViewLoaded) return;
    [self ks999_invalidateBindings];
    // The provider is the only catalog authority; no fallback names or indexes.
    self.catalog = ks999_homeChannelCatalog() ?: @[];
    [self.tableView reloadData];
    if (!self.catalog.count) [self ks999_scheduleCatalogRetry];
}
- (void)ks999_scheduleCatalogRetry {
    static const int64_t delays[] = {100, 300, 700, 1500, 2500};
    if (!self.catalogVisible || self.catalogAttempt >= sizeof(delays) / sizeof(delays[0])) return;
    NSUInteger generation = self.bindingGeneration;
    int64_t delay = delays[self.catalogAttempt] * NSEC_PER_MSEC;
    self.catalogAttempt += 1;
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay), dispatch_get_main_queue(), ^{
        KS999HomeChannelSettingsController *page = weakSelf;
        if (!page.catalogVisible || generation != page.bindingGeneration || page.catalog.count) return;
        if ([page ks999_isCurrentPage]) [page ks999_refresh];
        else [page ks999_scheduleCatalogRetry];
    });
}
- (void)ks999_retryEmptyCatalog {
    if (!self.catalogVisible || self.catalog.count || ![self ks999_isCurrentPage]) return;
    self.catalogAttempt = 0;
    [self ks999_refresh];
}
- (void)ks999_catalogActive:(NSNotification *)notification {
    [self ks999_retryEmptyCatalog];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:NO];
    if (tableView == self.tableView && indexPath.section == 0 && indexPath.row == 0)
        [self ks999_retryEmptyCatalog];
}
- (void)ks999_preferencesChanged:(NSNotification *)notification {
    if (![notification.name isEqualToString:KS999HomeChannelPreferencesDidChangeNotification]) return;
    if (!NSThread.isMainThread) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf ks999_refresh]; });
        return;
    }
    [self ks999_refresh]; // Read latest state, never replay notification payloads.
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 2; // Dynamic channels and the independent sorting-button preference.
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? MAX((NSInteger)self.catalog.count, 1) : 1;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"首页频道" : @"排序按钮";
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section == 0 ? @"开启开关表示隐藏，关闭表示保留；至少保留一个频道。" : @"排序按钮独立设置，不改变频道选择。";
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    KS999HomeChannelCell *cell = [tableView dequeueReusableCellWithIdentifier:@"KS999HomeChannelCell" forIndexPath:indexPath];
    [cell ks999_clearBinding];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.adjustsFontForContentSizeCategory = YES;
    cell.textLabel.numberOfLines = 0;
    cell.textLabel.textColor = UIColor.labelColor;
    cell.accessibilityIdentifier = nil;
    if (indexPath.section == 0 && self.catalog.count == 0) {
        cell.textLabel.text = @"暂未读取到首页频道，点此重试";
        cell.textLabel.textColor = UIColor.secondaryLabelColor;
        cell.accessibilityIdentifier = @"com.ygxmm.ks999.home-channel-empty";
        return cell; // No guessed channel and no switch in the empty state.
    }
    BOOL sort = indexPath.section == 1;
    NSDictionary *entry = sort ? nil : self.catalog[(NSUInteger)indexPath.row];
    NSString *identifier = sort ? nil : entry[@"id"];
    cell.channelID = identifier;
    cell.sortBinding = sort;
    cell.bindingGeneration = self.bindingGeneration;
    cell.textLabel.text = sort ? @"隐藏频道排序按钮" : [@"隐藏" stringByAppendingString:entry[@"title"]];
    KS999HomeChannelSwitch *toggle = [KS999HomeChannelSwitch new];
    toggle.bindingOwner = self;
    toggle.bindingCell = cell;
    toggle.channelID = identifier;
    toggle.sortBinding = sort;
    toggle.bindingGeneration = self.bindingGeneration;
    [toggle setOn:sort ? ks999_isHomeChannelSortHidden() : ks999_isHomeChannelHidden(identifier) animated:NO];
    toggle.accessibilityLabel = cell.textLabel.text;
    toggle.accessibilityHint = @"开启隐藏，关闭保留。";
    toggle.accessibilityIdentifier = sort ? @"com.ygxmm.ks999.home-channel-sort-switch" :
        [@"com.ygxmm.ks999.home-channel-switch." stringByAppendingString:identifier];
    cell.accessoryView = toggle;
    [toggle addTarget:self action:@selector(ks999_switchChanged:) forControlEvents:UIControlEventValueChanged];
    return cell;
}
- (void)ks999_showFailure:(NSString *)message {
    if (![self ks999_isCurrentPage]) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"未保存"
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)ks999_switchChanged:(KS999HomeChannelSwitch *)sender {
    if (!NSThread.isMainThread || ![sender isKindOfClass:KS999HomeChannelSwitch.class] ||
        ![self ks999_isCurrentPage] || !sender.enabled || sender.bindingOwner != self ||
        sender.bindingGeneration != self.bindingGeneration) return;
    KS999HomeChannelCell *cell = sender.bindingCell;
    UITableView *table = self.tableView;
    if (![cell isKindOfClass:KS999HomeChannelCell.class] || cell.accessoryView != sender ||
        cell.bindingGeneration != self.bindingGeneration || cell.sortBinding != sender.sortBinding ||
        !cell.window || cell.window != self.viewIfLoaded.window || sender.window != cell.window ||
        table.window != cell.window || table.delegate != self || table.dataSource != self ||
        ![sender isDescendantOfView:cell] || ![cell isDescendantOfView:table]) return;
    NSIndexPath *path = [table indexPathForCell:cell];
    if (!path || [table cellForRowAtIndexPath:path] != cell) return;
    BOOL desired = sender.isOn;
    if (sender.sortBinding) {
        if (path.section != 1 || path.row != 0 || sender.channelID || cell.channelID) return;
        ks999_setHomeChannelSortHidden(desired);
        [self ks999_refresh];
        return;
    }
    NSString *identifier = [sender.channelID copy];
    if (path.section != 0 || (NSUInteger)path.row >= self.catalog.count ||
        ![identifier isKindOfClass:NSString.class] || identifier.length == 0 ||
        ![cell.channelID isEqualToString:identifier] ||
        ![self.catalog[(NSUInteger)path.row][@"id"] isEqualToString:identifier]) return;
    // Revalidate the displayed catalog before writing; reorder/removal cannot
    // silently turn an old event into a different channel's preference.
    NSArray *latest = ks999_homeChannelCatalog();
    if (![latest isEqualToArray:self.catalog]) {
        [sender setOn:ks999_isHomeChannelHidden(identifier) animated:NO];
        [self ks999_refresh];
        [self ks999_showFailure:@"频道目录已变化，请打开首页后再返回。原设置未改变。"];
        return;
    }
    BOOL saved = ks999_setHomeChannelHidden(identifier, desired);
    // A synchronous preference notification may already have retired sender.
    if (sender.bindingOwner == self && sender.bindingGeneration == self.bindingGeneration && cell.accessoryView == sender)
        [sender setOn:ks999_isHomeChannelHidden(identifier) animated:NO];
    [self ks999_refresh]; // Always display the committed value, including NO.
    if (!saved)
        [self ks999_showFailure:@"至少保留一个频道；频道目录也可能已变化。请确认后重试。"];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (self.isViewLoaded && [self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection])
        [self ks999_applyPageAppearance];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self ks999_applyPageAppearance];
    [self ks999_refresh]; // Return from another page with a fresh catalog/state.
    [self.navigationController setNavigationBarHidden:NO animated:animated];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.navigationController == self.managedNavigation && self.navigationController.topViewController == self && self.view.window) {
        self.catalogVisible = YES;
        self.catalogAttempt = 0;
        [self ks999_refresh]; // Also rebind after a cancelled interactive pop.
        [self.navigationController setNavigationBarHidden:NO animated:NO];
    }
}
- (void)viewWillDisappear:(BOOL)animated {
    self.catalogVisible = NO;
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
