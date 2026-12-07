#import "KS999AboutController.h"
#import "KS999NativeFactory.h"
#import <objc/message.h>
#import <math.h>

#ifndef KS999_PACKAGE_VERSION
#error KS999_PACKAGE_VERSION must match the version used to build the package
#endif
#define KS999_STRINGIFY_INNER(value) #value
#define KS999_STRINGIFY(value) KS999_STRINGIFY_INNER(value)

static NSString *const KS999AboutTitle = @"关于插件";
static NSString *const KS999LicenseTitle = @"开源声明";
static NSString *const KS999RepositoryURL = @"https://github.com/ygxmm/KS999";

// 完整许可随动态库内嵌，离线及独立 dylib 均可阅读。
static NSString *const KS999LicenseText =
    @"MIT License\n\n"
    @"Copyright (c) 2026 ygxmm\n\n"
    @"Permission is hereby granted, free of charge, to any person obtaining a copy\n"
    @"of this software and associated documentation files (the \"Software\"), to deal\n"
    @"in the Software without restriction, including without limitation the rights\n"
    @"to use, copy, modify, merge, publish, distribute, sublicense, and/or sell\n"
    @"copies of the Software, and to permit persons to whom the Software is\n"
    @"furnished to do so, subject to the following conditions:\n\n"
    @"The above copyright notice and this permission notice shall be included in all\n"
    @"copies or substantial portions of the Software.\n\n"
    @"THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR\n"
    @"IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,\n"
    @"FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE\n"
    @"AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER\n"
    @"LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,\n"
    @"OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE\n"
    @"SOFTWARE.\n";

// 原生单元格负责外观，外层控件只保留一个点击入口。
@interface KS999AboutRow : UIControl
@property (nonatomic, strong) KSSettingItemCell *nativeCell;
@property (nonatomic) KS999AboutSection section;
@property (nonatomic, copy) KS999AboutActivation activate;
@end

@implementation KS999AboutRow
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [self.nativeCell setHighlighted:highlighted animated:NO];
}
- (void)ks999_handleTap {
    [self accessibilityActivate];
}
- (BOOL)accessibilityActivate {
    return self.enabled && self.window && self.activate && self.activate(self.section);
}
@end

static KS999AboutRow *ks999_makeAboutRow(KS999AboutSection section, NSString *title,
                                          NSString *identifier, NSString *icon,
                                          BOOL first, KS999AboutActivation activate) {
    KSSettingItem *item = ks999_makeNativeSetting(title, identifier, NO);
    if (!item) return nil;
    item.settingItemType = 2;
    item.firstInCard = first;
    item.lastInCard = !first;
    item.cardShowsSeparator = first;
    item.image = [[UIImage systemImageNamed:icon] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    item.indicatorImage = [[UIImage systemImageNamed:@"chevron.forward"]
        imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];

    KSSettingItemCell *cell = ks999_makeNativeSettingCell(item, nil);
    if (!cell || cell.baseSettingItem != item) return nil;
    CGFloat height = [cell.class cellHeightWithItem:item];
    if (!isfinite(height) || height <= 0) return nil;

    KS999AboutRow *row = [KS999AboutRow new];
    row.section = section;
    row.activate = activate;
    row.nativeCell = cell;
    row.isAccessibilityElement = YES;
    row.accessibilityTraits = UIAccessibilityTraitButton;
    row.accessibilityLabel = title;
    row.accessibilityIdentifier = identifier;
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
        [cell.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
    ]];
    return row;
}

UIStackView *ks999_makeAboutGroup(KS999AboutActivation activate) {
    KS999AboutRow *aboutRow = ks999_makeAboutRow(KS999AboutSectionPlugin, KS999AboutTitle,
        @"com.ygxmm.ks999.about-row", @"info.circle", YES, activate);
    KS999AboutRow *licenseRow = ks999_makeAboutRow(KS999AboutSectionLicense, KS999LicenseTitle,
        @"com.ygxmm.ks999.license-row", @"doc.text", NO, activate);
    if (!aboutRow || !licenseRow) return nil;

    UILabel *title = ks999_makeSettingsGroupTitle(@"关于");
    UIStackView *heading = [[UIStackView alloc] initWithArrangedSubviews:@[title]];
    heading.layoutMarginsRelativeArrangement = YES;
    heading.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(8, 16, 8, 16);
    UIStackView *group = [[UIStackView alloc] initWithArrangedSubviews:@[heading, aboutRow, licenseRow]];
    group.axis = UILayoutConstraintAxisVertical;
    return group;
}

@interface KS999AboutController ()
@property (nonatomic) KS999AboutSection section;
@end

@implementation KS999AboutController
- (instancetype)initWithSection:(KS999AboutSection)section {
    self = [super initWithNibName:nil bundle:nil];
    if (self) _section = section;
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.section == KS999AboutSectionLicense ? KS999LicenseTitle : KS999AboutTitle;
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    UIColor *background = self.nativeBackground ?: UIColor.systemGroupedBackgroundColor;
    self.view.backgroundColor = background;
    self.view.opaque = YES;
    UINavigationBarAppearance *appearance = [UINavigationBarAppearance new];
    [appearance configureWithOpaqueBackground];
    appearance.backgroundColor = background;
    self.navigationItem.standardAppearance = appearance;
    self.navigationItem.scrollEdgeAppearance = appearance;
    self.navigationItem.compactAppearance = appearance;
    UITextView *text = [UITextView new];
    text.translatesAutoresizingMaskIntoConstraints = NO;
    text.editable = NO;
    text.selectable = YES;
    text.adjustsFontForContentSizeCategory = YES;
    text.backgroundColor = background;
    text.textColor = UIColor.labelColor;
    text.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    text.textContainerInset = UIEdgeInsetsMake(20, 19, 28, 19);
    text.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    text.accessibilityIdentifier = self.section == KS999AboutSectionLicense ?
        @"com.ygxmm.ks999.license-text" : @"com.ygxmm.ks999.about-text";
    NSString *body = self.section == KS999AboutSectionLicense ? KS999LicenseText :
        [NSString stringWithFormat:@"KS999 · 快手增强\n\n版本：%@\n维护者：ygxmm\n\n项目主页\n%@\n\n开发说明\n本插件代码由 AI 编写。\n\n适配快手 14.10.40（10112）。这是独立开源插件，与快手官方无关联。\n\n本插件采用 MIT 许可证；完整许可可在「开源声明」中离线阅读。",
         @KS999_STRINGIFY(KS999_PACKAGE_VERSION), KS999RepositoryURL];
    NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
    paragraph.paragraphSpacing = 8;
    NSMutableAttributedString *attributed = [[NSMutableAttributedString alloc] initWithString:body attributes:@{
        NSFontAttributeName:text.font, NSForegroundColorAttributeName:UIColor.labelColor,
        NSParagraphStyleAttributeName:paragraph
    }];
    if (self.section == KS999AboutSectionPlugin) {
        NSRange link = [body rangeOfString:KS999RepositoryURL];
        if (link.location != NSNotFound) [attributed addAttribute:NSLinkAttributeName
            value:[NSURL URLWithString:KS999RepositoryURL] range:link];
    }
    text.attributedText = attributed;
    [self.view addSubview:text];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [text.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [text.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [text.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [text.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
    ]];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    UINavigationController *navigation = self.managedNavigation;
    UIViewController *owner = self.navigationOwner;
    if (!navigation || self.navigationController != navigation ||
        (owner && [navigation.viewControllers containsObject:owner])) return;
    const BOOL previousHidden = self.previousNavigationHidden;
    // 设置页也被跨级移出时，详情负责归还；取消交互返回时不抢写宿主。
    void (^finish)(void) = ^{
        if ((!owner || ![navigation.viewControllers containsObject:owner]) && !navigation.navigationBarHidden)
            [navigation setNavigationBarHidden:previousHidden animated:NO];
    };
    id<UIViewControllerTransitionCoordinator> transition = self.transitionCoordinator;
    if (transition && [transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
        if (!context.isCancelled) finish();
    }]) return;
    finish();
}
@end
