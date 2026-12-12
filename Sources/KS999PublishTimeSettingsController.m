#import "KS999PublishTimeSettingsController.h"
#import "KS999Config.h"
#import <objc/message.h>
#import <math.h>

@interface KS999PublishTimeSettingsController () <UITextFieldDelegate>
@property (nonatomic, strong) UIColor *nativeBackground;
@property (nonatomic, weak) UIViewController *navigationOwner;
@property (nonatomic, weak) UINavigationController *managedNavigation;
@property (nonatomic) BOOL previousNavigationHidden;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UISwitch *timeSwitch;
@property (nonatomic, strong) UITextField *codeField;
@property (nonatomic, strong) UILabel *currentCode;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *preview;
@property (nonatomic, strong) UIView *swatch;
@property (nonatomic, copy) NSString *committedHex;
@property (nonatomic) BOOL draftDirty;
@end

@implementation KS999PublishTimeSettingsController
- (UILabel *)ks999_label:(NSString *)text {
    UILabel *label = [UILabel new];
    label.text = text;
    label.numberOfLines = 0;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = UIColor.labelColor;
    return label;
}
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
    self.swatch.layer.borderColor = UIColor.secondaryLabelColor.CGColor;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"发布时间";
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.edgesForExtendedLayout = UIRectEdgeAll;
    self.extendedLayoutIncludesOpaqueBars = YES;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"保存"
        style:UIBarButtonItemStyleDone target:self action:@selector(ks999_saveCode:)];
    UIScrollView *scroll = [UIScrollView new];
    self.scrollView = scroll;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    scroll.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    [self.view addSubview:scroll];

    UILabel *toggleTitle = [self ks999_label:@"显示具体发布时间"];
    self.timeSwitch = [UISwitch new];
    self.timeSwitch.on = ks999_isPublishTimeEnabled(); // Read only; default remains off.
    self.timeSwitch.accessibilityLabel = toggleTitle.text;
    self.timeSwitch.accessibilityIdentifier = @"com.ygxmm.ks999.publish-time-switch";
    [self.timeSwitch addTarget:self action:@selector(ks999_timeChanged:) forControlEvents:UIControlEventValueChanged];
    [self.timeSwitch setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *toggle = [[UIStackView alloc] initWithArrangedSubviews:@[toggleTitle, self.timeSwitch]];
    toggle.axis = UILayoutConstraintAxisHorizontal;
    toggle.alignment = UIStackViewAlignmentCenter;
    toggle.spacing = 12;
    UILabel *hint = [self ks999_label:@"在文案下显示 yyyy.MM.dd HH:mm，独立于其他功能。"];
    hint.textColor = UIColor.secondaryLabelColor;
    UILabel *heading = [self ks999_label:@"时间颜色代码"];
    self.codeField = [UITextField new];
    self.codeField.borderStyle = UITextBorderStyleRoundedRect;
    self.codeField.font = [UIFont monospacedSystemFontOfSize:17 weight:UIFontWeightRegular];
    self.codeField.adjustsFontForContentSizeCategory = YES;
    self.codeField.placeholder = @"#RRGGBB 或 #RRGGBBAA";
    self.codeField.accessibilityLabel = @"时间颜色代码，透明度在最后两位";
    self.codeField.accessibilityIdentifier = @"com.ygxmm.ks999.publish-time-code";
    self.codeField.keyboardType = UIKeyboardTypeASCIICapable;
    self.codeField.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    self.codeField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.codeField.spellCheckingType = UITextSpellCheckingTypeNo;
    self.codeField.smartQuotesType = UITextSmartQuotesTypeNo;
    self.codeField.smartDashesType = UITextSmartDashesTypeNo;
    self.codeField.returnKeyType = UIReturnKeyDone;
    self.codeField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.codeField.delegate = self;
    [self.codeField addTarget:self action:@selector(ks999_codeChanged:) forControlEvents:UIControlEventEditingChanged];
    // Do not filter individual keystrokes: paste, replacement and marked text use the same parser on save.
    UILabel *example = [self ks999_label:@"示例：#FFCC00（金色）；#FFFFFFD9（白色约 85% 不透明）。可省略 #，允许首尾空白；6 位默认完全不透明，8 位最后 AA 为透明度。输入后点「保存」或键盘「完成」。"];
    example.textColor = UIColor.secondaryLabelColor;
    self.currentCode = [self ks999_label:@""];
    self.currentCode.accessibilityIdentifier = @"com.ygxmm.ks999.publish-time-current-code";
    self.statusLabel = [self ks999_label:@""];
    self.statusLabel.accessibilityIdentifier = @"com.ygxmm.ks999.publish-time-code-status";
    self.preview = [self ks999_label:@"2026.12.12 18:30"];
    self.preview.textAlignment = NSTextAlignmentCenter;
    self.preview.backgroundColor = UIColor.darkGrayColor;
    self.preview.accessibilityIdentifier = @"com.ygxmm.ks999.publish-time-preview";
    self.swatch = [UIView new];
    self.swatch.layer.cornerRadius = 4;
    self.swatch.layer.borderWidth = 1;
    self.swatch.isAccessibilityElement = YES;
    self.swatch.accessibilityLabel = @"已保存的时间颜色";
    UIStackView *sample = [[UIStackView alloc] initWithArrangedSubviews:@[self.preview, self.swatch]];
    sample.axis = UILayoutConstraintAxisHorizontal;
    sample.spacing = 12;
    [self.swatch.widthAnchor constraintEqualToConstant:44].active = YES;
    [sample.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
    UIStackView *group = [[UIStackView alloc] initWithArrangedSubviews:@[
        toggle, hint, heading, self.codeField, example, self.currentCode, sample, self.statusLabel]];
    group.axis = UILayoutConstraintAxisVertical;
    group.spacing = 16;
    group.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:group];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    UILayoutGuide *content = scroll.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [group.topAnchor constraintEqualToAnchor:content.topAnchor constant:20],
        [group.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-28],
        [group.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:19],
        [group.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-19],
        [group.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-38],
        [self.codeField.heightAnchor constraintGreaterThanOrEqualToConstant:44]
    ]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(ks999_preferencesChanged:)
        name:KS999PublishTimePreferencesDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(ks999_keyboardChanged:)
        name:UIKeyboardWillChangeFrameNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(ks999_keyboardChanged:)
        name:UIKeyboardWillHideNotification object:nil];
    [self ks999_refreshCommittedColor];
    [self ks999_applyPageAppearance];
}
- (BOOL)ks999_isCurrentPage {
    UINavigationController *navigation = self.managedNavigation;
    return NSThread.isMainThread && navigation && self.navigationController == navigation &&
        navigation.topViewController == self && self.viewIfLoaded.window &&
        self.viewIfLoaded.window == navigation.viewIfLoaded.window &&
        !navigation.transitionCoordinator && !self.transitionCoordinator &&
        !navigation.presentedViewController && !self.presentedViewController &&
        !self.isBeingDismissed && !self.isMovingFromParentViewController;
}
- (void)ks999_refreshCommittedColor {
    if (!NSThread.isMainThread || !self.isViewLoaded) return;
    [self.timeSwitch setOn:ks999_isPublishTimeEnabled() animated:NO];
    NSString *hex = ks999_publishTimeColorHex();
    UIColor *color = ks999_publishTimeColorForHex(hex);
    if (!color) return;
    self.committedHex = hex;
    self.currentCode.text = [@"当前颜色：" stringByAppendingString:hex];
    self.preview.textColor = color;
    self.swatch.backgroundColor = color;
    self.swatch.accessibilityValue = hex;
    // Notifications can be for the switch. Never replace an in-progress/invalid draft.
    if (!self.draftDirty && !self.codeField.isFirstResponder) self.codeField.text = hex;
}
- (void)ks999_preferencesChanged:(NSNotification *)notification {
    if (!NSThread.isMainThread || ![notification.name isEqualToString:KS999PublishTimePreferencesDidChangeNotification]) return;
    [self ks999_refreshCommittedColor];
}
- (void)ks999_codeChanged:(UITextField *)sender {
    if (!NSThread.isMainThread || sender != self.codeField) return;
    self.draftDirty = YES;
    self.statusLabel.text = @"尚未保存；下方预览为当前已保存颜色。";
    self.statusLabel.textColor = UIColor.secondaryLabelColor;
}
- (void)ks999_saveCode:(id)sender {
    if (![self ks999_isCurrentPage]) return;
    NSString *draft = self.codeField.text ?: @"";
    if (!ks999_publishTimeColorForHex(draft)) {
        self.statusLabel.textColor = UIColor.systemRedColor;
        self.statusLabel.text = @"颜色代码无效：请输入 6 或 8 位十六进制（0–9、A–F），例如 #FFCC00 或 #FFFFFFD9。原颜色未改变。";
        UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, self.statusLabel.text);
        return;
    }
    if (!ks999_setPublishTimeColorHex(draft)) {
        self.statusLabel.textColor = UIColor.systemRedColor;
        self.statusLabel.text = @"颜色未保存，请检查代码后重试；原颜色保留。";
        return;
    }
    self.draftDirty = NO;
    [self.view endEditing:YES];
    [self ks999_refreshCommittedColor]; // Always read the committed canonical code back from config.
    self.codeField.text = self.committedHex;
    self.statusLabel.textColor = UIColor.secondaryLabelColor;
    self.statusLabel.text = @"已保存，预览已更新。";
}
- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    if (textField != self.codeField) return NO;
    [self ks999_saveCode:textField];
    return NO;
}
- (void)textFieldDidBeginEditing:(UITextField *)textField {
    if (textField == self.codeField)
        [self.scrollView scrollRectToVisible:[textField convertRect:textField.bounds toView:self.scrollView] animated:YES];
}
- (void)ks999_timeChanged:(UISwitch *)sender {
    if (sender != self.timeSwitch || ![self ks999_isCurrentPage]) return;
    ks999_setPublishTimeEnabled(sender.isOn);
}
- (void)ks999_keyboardChanged:(NSNotification *)notification {
    if (!NSThread.isMainThread || !self.viewIfLoaded.window || self.navigationController.topViewController != self) return;
    CGFloat overlap = 0;
    if (![notification.name isEqualToString:UIKeyboardWillHideNotification]) {
        CGRect keyboard = [self.view convertRect:[notification.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue] fromView:nil];
        CGRect frame = [self.scrollView convertRect:self.scrollView.bounds toView:self.view];
        CGRect intersection = CGRectIntersection(frame, keyboard);
        if (!CGRectIsNull(intersection) && CGRectGetMaxY(intersection) >= CGRectGetMaxY(frame) - 1)
            overlap = CGRectGetHeight(intersection);
    }
    if (!isfinite(overlap) || overlap < 0) return;
    UIEdgeInsets insets = UIEdgeInsetsMake(0, 0, overlap, 0);
    self.scrollView.contentInset = insets;
    self.scrollView.scrollIndicatorInsets = insets;
    if (self.codeField.isFirstResponder)
        [self.scrollView scrollRectToVisible:CGRectInset([self.codeField convertRect:self.codeField.bounds toView:self.scrollView], 0, -12) animated:YES];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (self.isViewLoaded && [self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection])
        [self ks999_applyPageAppearance];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self ks999_applyPageAppearance];
    [self ks999_refreshCommittedColor];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.navigationController == self.managedNavigation && self.navigationController.topViewController == self && self.view.window)
        [self.navigationController setNavigationBarHidden:NO animated:NO];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.view endEditing:YES];
    self.scrollView.contentInset = UIEdgeInsetsZero;
    self.scrollView.scrollIndicatorInsets = UIEdgeInsetsZero;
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

BOOL ks999_openPublishTimeSettings(UIViewController *owner, UIColor *background, BOOL previousNavigationHidden) {
    if (!NSThread.isMainThread || ![owner isKindOfClass:UIViewController.class]) return NO;
    UINavigationController *navigation = owner.navigationController;
    if (!navigation || navigation.topViewController != owner || !owner.viewIfLoaded.window ||
        owner.viewIfLoaded.window != navigation.viewIfLoaded.window ||
        ![navigation.viewControllers containsObject:owner] || navigation.transitionCoordinator || owner.transitionCoordinator ||
        navigation.presentedViewController || owner.presentedViewController || owner.isBeingPresented ||
        owner.isBeingDismissed || owner.isMovingFromParentViewController) return NO;
    KS999PublishTimeSettingsController *page = [KS999PublishTimeSettingsController new];
    page.nativeBackground = background;
    page.navigationOwner = owner;
    page.managedNavigation = navigation;
    page.previousNavigationHidden = previousNavigationHidden;
    [owner.view endEditing:YES];
    [navigation pushViewController:page animated:YES];
    return YES;
}
