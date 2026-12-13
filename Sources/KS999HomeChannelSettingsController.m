#import "KS999HomeChannelSettingsController.h"
#import "KS999HomeChannelDirectory.h"
#import "KS999HomeChannelPreferences.h"
#import "KS999HomeChannelRuntime.h"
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
@property (nonatomic) BOOL catalogConfirmed;
@property (nonatomic) BOOL bindingsInvalidated;
@property (nonatomic) BOOL pageVisible;
@property (nonatomic) NSUInteger bindingGeneration;
- (void)ks999_switchChanged:(KS999HomeChannelSwitch *)sender;
- (void)ks999_syncVisibleSwitches;
- (void)ks999_updateCatalogFromSnapshot;
- (void)ks999_resumeAfterTransition:(id<UIViewControllerTransitionCoordinator>)transition;
- (void)ks999_finishAppearance;
- (void)ks999_bindCell:(KS999HomeChannelCell *)cell atIndexPath:(NSIndexPath *)indexPath;
- (void)ks999_rebindVisibleSwitches;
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
- (void)ks999_updateRetryPrompt {
    NSString *prompt = self.catalog.count && !self.catalogConfirmed ? @"频道尚未确认，轻点任一频道行重试" : nil;
    if (self.navigationItem.prompt != prompt) self.navigationItem.prompt = prompt;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"自定义隐藏";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 52;
    [self.tableView registerClass:KS999HomeChannelCell.class forCellReuseIdentifier:@"KS999HomeChannelCell"];
    self.catalog = ks999_homeChannelCatalog() ?: @[];
    self.catalogConfirmed = self.catalog.count && ks999_homeChannelCatalogIsConfirmed();
    [self ks999_updateRetryPrompt];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(ks999_preferencesChanged:)
        name:KS999HomeChannelPreferencesDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(ks999_catalogChanged:)
        name:KS999HomeChannelCatalogDidChangeNotification object:nil];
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
    self.bindingsInvalidated = YES;
    for (UITableViewCell *cell in self.tableView.visibleCells)
        if ([cell isKindOfClass:KS999HomeChannelCell.class])
            [(KS999HomeChannelCell *)cell ks999_clearBinding];
}
- (void)ks999_syncVisibleSwitches {
    if (!self.pageVisible || ![self ks999_isCurrentPage]) return;
    NSArray *snapshot = ks999_homeChannelCatalog();
    BOOL confirmed = self.catalogConfirmed && [snapshot isEqualToArray:self.catalog] && ks999_homeChannelCatalogIsConfirmed();
    for (UITableViewCell *rawCell in self.tableView.visibleCells) {
        if (![rawCell isKindOfClass:KS999HomeChannelCell.class]) continue;
        KS999HomeChannelCell *cell = (KS999HomeChannelCell *)rawCell;
        KS999HomeChannelSwitch *toggle = [cell.accessoryView isKindOfClass:KS999HomeChannelSwitch.class] ? (KS999HomeChannelSwitch *)cell.accessoryView : nil;
        if (!toggle || toggle.bindingOwner != self || toggle.bindingCell != cell ||
            toggle.bindingGeneration != self.bindingGeneration || cell.bindingGeneration != self.bindingGeneration ||
            toggle.sortBinding != cell.sortBinding || !cell.window || cell.window != self.viewIfLoaded.window) continue;
        NSIndexPath *path = [self.tableView indexPathForCell:cell];
        if (!path || [self.tableView cellForRowAtIndexPath:path] != cell) continue;
        if (toggle.sortBinding) {
            if (path.section != 1 || path.row != 0 || toggle.channelID || cell.channelID) continue;
            [toggle setOn:ks999_isHomeChannelSortHidden() animated:NO];
            toggle.enabled = YES;
        } else {
            NSString *identifier = toggle.channelID;
            if (path.section != 0 || (NSUInteger)path.row >= self.catalog.count ||
                ![identifier isKindOfClass:NSString.class] || ![cell.channelID isEqualToString:identifier] ||
                ![self.catalog[(NSUInteger)path.row][@"id"] isEqualToString:identifier]) continue;
            [toggle setOn:ks999_isHomeChannelHidden(identifier) animated:NO];
            toggle.enabled = confirmed;
        }
    }
}
- (void)ks999_updateCatalogFromSnapshot {
    // The shared snapshot holds the latest change while covered. Keep the table's
    // data source intact until it is safe to update the matching section too.
    if (!self.pageVisible || ![self ks999_isCurrentPage]) return;
    NSArray<NSDictionary<NSString *, id> *> *latest = ks999_homeChannelCatalog();
    self.catalogConfirmed = latest.count && ks999_homeChannelCatalogIsConfirmed();
    if (latest.count && ![latest isEqualToArray:self.catalog]) {
        self.catalog = latest;
        [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0] withRowAnimation:UITableViewRowAnimationNone];
    }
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
    [self ks999_updateCatalogFromSnapshot];
    [self ks999_requestCatalogIfNeeded];
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:NO];
    if (tableView != self.tableView || !indexPath || indexPath.section != 0 ||
        (NSUInteger)indexPath.row >= MAX(self.catalog.count, (NSUInteger)1) ||
        ![self ks999_isCurrentPage]) return;
    // The placeholder and every cached channel row share the same retry action.
    if (!ks999_homeChannelCatalogIsConfirmed()) [self ks999_requestCatalogIfNeeded];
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
    [self ks999_bindCell:cell atIndexPath:indexPath];
    return cell;
}
- (void)ks999_bindCell:(KS999HomeChannelCell *)cell atIndexPath:(NSIndexPath *)indexPath {
    [cell ks999_clearBinding];
    BOOL sort = indexPath.section == 1;
    if (!sort && (indexPath.section != 0 || (NSUInteger)indexPath.row >= self.catalog.count)) return;
    NSDictionary *entry = sort ? nil : self.catalog[(NSUInteger)indexPath.row];
    cell.textLabel.text = sort ? @"隐藏频道排序按钮" : [@"隐藏" stringByAppendingString:entry[@"title"]];
    NSString *identifier = sort ? nil : entry[@"id"];
    cell.channelID = identifier;
    cell.sortBinding = sort;
    cell.bindingGeneration = self.bindingGeneration;
    KS999HomeChannelSwitch *toggle = [KS999HomeChannelSwitch new];
    toggle.bindingOwner = self;
    toggle.bindingCell = cell;
    toggle.channelID = identifier;
    toggle.sortBinding = sort;
    toggle.bindingGeneration = self.bindingGeneration;
    [toggle setOn:sort ? ks999_isHomeChannelSortHidden() : ks999_isHomeChannelHidden(identifier) animated:NO];
    toggle.enabled = sort || self.catalogConfirmed;
    toggle.accessibilityLabel = cell.textLabel.text;
    toggle.accessibilityHint = @"开启隐藏，关闭保留。";
    toggle.accessibilityIdentifier = sort ? @"com.ygxmm.ks999.home-channel-sort-switch" :
        [@"com.ygxmm.ks999.home-channel-switch." stringByAppendingString:identifier];
    cell.accessoryView = toggle;
    [toggle addTarget:self action:@selector(ks999_switchChanged:) forControlEvents:UIControlEventValueChanged];
}
- (void)ks999_rebindVisibleSwitches {
    if (!NSThread.isMainThread || !self.isViewLoaded) return;
    for (UITableViewCell *rawCell in self.tableView.visibleCells) {
        if (![rawCell isKindOfClass:KS999HomeChannelCell.class]) continue;
        NSIndexPath *path = [self.tableView indexPathForCell:rawCell];
        if (!path || [self.tableView cellForRowAtIndexPath:path] != rawCell) continue;
        [self ks999_bindCell:(KS999HomeChannelCell *)rawCell atIndexPath:path];
    }
    self.bindingsInvalidated = NO;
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
        // Alerts may cover the table without triggering another viewDidAppear.
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf ks999_resumeAfterTransition:weakAlert.transitionCoordinator];
        });
    }]];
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
        [self ks999_syncVisibleSwitches];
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
    if (![latest isEqualToArray:self.catalog] || !ks999_homeChannelCatalogIsConfirmed()) {
        [sender setOn:ks999_isHomeChannelHidden(identifier) animated:NO];
        [self ks999_updateCatalogFromSnapshot];
        [self ks999_showFailure:@"频道目录已变化或尚未确认，原设置未改变。请确认后重试。"];
        return;
    }
    BOOL saved = ks999_setHomeChannelHidden(identifier, desired);
    // Read the committed value even when the setter refuses the write.
    [self ks999_syncVisibleSwitches];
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
    // Seeded before the first frame. Wait for viewDidAppear on a return transition.
    [self ks999_updateCatalogFromSnapshot];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
}
- (void)ks999_finishAppearance {
    if (![self ks999_isCurrentPage]) return;
    BOOL firstDisplay = !self.pageVisible;
    self.pageVisible = YES;
    [self ks999_updateCatalogFromSnapshot];
    if (self.bindingsInvalidated) [self ks999_rebindVisibleSwitches];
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
