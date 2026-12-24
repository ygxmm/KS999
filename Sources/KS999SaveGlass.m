#import "KS999SaveGlass.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static const CGFloat KS999GlassRowHeight = 50.0;
static const CGFloat KS999GlassPadding = 7.0;

static BOOL KS999GlassMain(void) {
    BOOL main = NSThread.isMainThread;
    NSCAssert(main, @"KS999 毛玻璃组件必须在主线程调用");
    return main;
}
static CGFloat KS999GlassClamp(CGFloat value, CGFloat low, CGFloat high) {
    return MIN(MAX(value, low), MAX(low, high));
}
static UIColor *KS999GlassMint(void) {
    return [UIColor colorWithRed:0.69 green:0.95 blue:0.87 alpha:1];
}
static UIColor *KS999GlassOrange(void) {
    return [UIColor colorWithRed:1 green:0.70 blue:0.48 alpha:1];
}
static UIFont *KS999GlassFont(CGFloat size, UIFontWeight weight, CGFloat maximum) {
    return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline]
            scaledFontForFont:[UIFont systemFontOfSize:size weight:weight]
            maximumPointSize:maximum];
}
static UIImage *KS999GlassSymbol(NSString *name, CGFloat size) {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:size
                                                                                       weight:UIImageSymbolWeightSemibold];
    return [UIImage systemImageNamed:name withConfiguration:config];
}
static NSString *KS999GlassString(NSArray<NSString *> *array, NSUInteger index) {
    return index < array.count && [array[index] isKindOfClass:NSString.class] ? array[index] : @"";
}
static NSString *KS999GlassTitle(NSString *value) {
    __block NSUInteger count = 0;
    __block NSRange end = NSMakeRange(0, 0);
    [value enumerateSubstringsInRange:NSMakeRange(0, value.length)
                              options:NSStringEnumerationByComposedCharacterSequences | NSStringEnumerationSubstringNotRequired
                           usingBlock:^(NSString *substring, NSRange substringRange, NSRange enclosingRange, BOOL *stop) {
        (void)substring; (void)enclosingRange;
        if (++count == 8) { end = NSMakeRange(0, NSMaxRange(substringRange)); *stop = YES; }
    }];
    return end.length ? [value substringWithRange:end] : value;
}
static CGRect KS999GlassSafeRect(UIWindow *window) {
    CGRect safe = UIEdgeInsetsInsetRect(window.bounds, window.safeAreaInsets);
    return CGRectInset(safe, 8, 8);
}
static CGRect KS999GlassClampRect(CGRect rect, CGRect safe) {
    rect.origin.x = KS999GlassClamp(rect.origin.x, CGRectGetMinX(safe), CGRectGetMaxX(safe) - rect.size.width);
    rect.origin.y = KS999GlassClamp(rect.origin.y, CGRectGetMinY(safe), CGRectGetMaxY(safe) - rect.size.height);
    return CGRectIntegral(rect);
}
// 仅持有窗口/锚点的弱引用；滚动不追着按钮跑，窗口尺寸变化时才重新取锚。
@interface KS999GlassAnchor : NSObject
@property (nonatomic, weak) UIView *button;
@property (nonatomic, weak) UIWindow *window;
@property (nonatomic) CGRect rect;
@property (nonatomic) CGRect windowBounds;
+ (nullable instancetype)anchorAtButton:(UIView *)button;
- (CGRect)currentRect;
@end

@implementation KS999GlassAnchor
+ (instancetype)anchorAtButton:(UIView *)button {
    UIWindow *window = button.window;
    if (!window || CGRectIsEmpty(button.bounds) || CGRectIsEmpty(KS999GlassSafeRect(window))) return nil;
    KS999GlassAnchor *anchor = [self new];
    anchor.button = button;
    anchor.window = window;
    anchor.windowBounds = window.bounds;
    anchor.rect = [button convertRect:button.bounds toView:window];
    if (CGRectIsNull(anchor.rect) || CGRectIsInfinite(anchor.rect) ||
        !CGRectIntersectsRect(anchor.rect, window.bounds)) return nil;
    return anchor;
}
- (CGRect)currentRect {
    UIWindow *window = self.window;
    if (!window) return self.rect;
    CGRect bounds = window.bounds;
    if (!CGRectEqualToRect(bounds, self.windowBounds)) {
        CGRect next = CGRectNull;
        if (self.button.window == window) next = [self.button convertRect:self.button.bounds toView:window];
        if (CGRectIsNull(next) || CGRectIsInfinite(next) || !CGRectIntersectsRect(next, bounds)) {
            CGFloat x = (CGRectGetMidX(self.rect) - CGRectGetMinX(self.windowBounds)) / MAX(1, self.windowBounds.size.width);
            CGFloat y = (CGRectGetMidY(self.rect) - CGRectGetMinY(self.windowBounds)) / MAX(1, self.windowBounds.size.height);
            next = self.rect;
            next.origin.x = CGRectGetMinX(bounds) + x * bounds.size.width - next.size.width / 2;
            next.origin.y = CGRectGetMinY(bounds) + y * bounds.size.height - next.size.height / 2;
        }
        self.rect = next;
        self.windowBounds = bounds;
    }
    return self.rect;
}
@end

// 左、右、上、下依次尝试；极端窄窗选择与原按钮重叠最少的位置。
static CGRect KS999GlassPlace(CGSize size, CGRect anchor, CGRect safe, BOOL menu) {
    CGFloat y = menu ? CGRectGetMaxY(anchor) - size.height + 4 : CGRectGetMidY(anchor) - size.height / 2;
    CGRect candidates[] = {
        CGRectMake(CGRectGetMinX(anchor) - 12 - size.width, y, size.width, size.height),
        CGRectMake(CGRectGetMaxX(anchor) + 12, y, size.width, size.height),
        CGRectMake(CGRectGetMidX(anchor) - size.width / 2, CGRectGetMinY(anchor) - 12 - size.height, size.width, size.height),
        CGRectMake(CGRectGetMidX(anchor) - size.width / 2, CGRectGetMaxY(anchor) + 12, size.width, size.height)
    };
    CGRect best = KS999GlassClampRect(candidates[0], safe);
    CGFloat bestOverlap = CGFLOAT_MAX;
    CGRect exclusion = CGRectInset(anchor, -4, -4);
    for (NSUInteger i = 0; i < 4; ++i) {
        CGRect rect = KS999GlassClampRect(candidates[i], safe);
        CGRect overlap = CGRectIntersection(rect, exclusion);
        CGFloat area = CGRectIsNull(overlap) ? 0 : overlap.size.width * overlap.size.height;
        if (area < bestOverlap) { best = rect; bestOverlap = area; }
        if (CGRectContainsRect(safe, candidates[i]) && area == 0) return CGRectIntegral(candidates[i]);
    }
    return best;
}
static void KS999GlassObserve(id object, SEL selector) {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:object selector:selector name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
    [center addObserver:object selector:selector name:UIContentSizeCategoryDidChangeNotification object:nil];
}

@interface KS999GlassRow : UIView
@property (nonatomic, strong) UIImageView *symbol;
@property (nonatomic, strong) UILabel *title;
@property (nonatomic, strong) UILabel *detail;
- (void)setChosen:(BOOL)chosen;
@end
@implementation KS999GlassRow
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.isAccessibilityElement = YES;
        _symbol = [UIImageView new];
        _symbol.contentMode = UIViewContentModeScaleAspectFit;
        _title = [UILabel new];
        _title.font = KS999GlassFont(15.5, UIFontWeightSemibold, 18);
        _title.adjustsFontSizeToFitWidth = YES;
        _title.minimumScaleFactor = 0.72;
        _detail = [UILabel new];
        _detail.font = KS999GlassFont(12.5, UIFontWeightMedium, 15);
        _detail.textAlignment = NSTextAlignmentRight;
        [self addSubview:_symbol]; [self addSubview:_title]; [self addSubview:_detail];
        [self setChosen:NO];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat detailWidth = self.detail.text.length ? MIN(43, ceil([self.detail sizeThatFits:CGSizeMake(43, 24)].width)) : 0;
    self.symbol.frame = CGRectMake(13, (self.bounds.size.height - 22) / 2, 22, 22);
    CGFloat right = self.bounds.size.width - 12;
    self.detail.frame = CGRectMake(right - detailWidth, 0, detailWidth, self.bounds.size.height);
    self.title.frame = CGRectMake(48, 0, MAX(1, right - 48 - detailWidth - (detailWidth ? 6 : 0)), self.bounds.size.height);
}
- (void)setChosen:(BOOL)chosen {
    UIColor *ink = [UIColor colorWithRed:0.06 green:0.17 blue:0.18 alpha:1];
    self.symbol.tintColor = chosen ? KS999GlassMint() : ink;
    self.title.textColor = chosen ? UIColor.whiteColor : ink;
    self.detail.textColor = chosen ? KS999GlassMint() : [ink colorWithAlphaComponent:0.72];
    self.accessibilityTraits = UIAccessibilityTraitButton | (chosen ? UIAccessibilityTraitSelected : 0);
}
@end

@interface KS999GlassMenu ()
@property (nonatomic, strong) KS999GlassAnchor *anchor;
@property (nonatomic, strong) UIVisualEffectView *surface;
@property (nonatomic, strong) UIView *selection;
@property (nonatomic, copy) NSArray<KS999GlassRow *> *rows;
@property (nonatomic, strong) UISelectionFeedbackGenerator *feedback;
@property (nonatomic) NSInteger selectedIndex;
@property (nonatomic) BOOL closing;
@property (nonatomic) BOOL attached;
@property (nonatomic) BOOL placing;
@end

@implementation KS999GlassMenu
+ (instancetype)showAtButton:(UIView *)button titles:(NSArray<NSString *> *)titles
                     symbols:(NSArray<NSString *> *)symbols details:(NSArray<NSString *> *)details {
    if (!KS999GlassMain() || !titles.count) return nil;
    KS999GlassAnchor *anchor = [KS999GlassAnchor anchorAtButton:button];
    if (!anchor) return nil;
    NSUInteger count = MIN((NSUInteger)3, titles.count);
    CGRect safe = KS999GlassSafeRect(anchor.window);
    if (safe.size.width < 120 || safe.size.height < count * KS999GlassRowHeight + 14) return nil;
    KS999GlassMenu *menu = [[self alloc] initWithFrame:CGRectZero];
    menu.anchor = anchor;
    menu.selectedIndex = NSNotFound;
    // 原长按/滑选手势始终留在原视图，不向窗口添加罩层。
    menu.userInteractionEnabled = NO;
    menu.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin;
    menu.layer.shadowColor = UIColor.blackColor.CGColor;
    menu.layer.shadowOpacity = 0.18;
    menu.layer.shadowRadius = 16;
    menu.layer.shadowOffset = CGSizeMake(0, 6);
    menu.surface = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialLight]];
    menu.surface.clipsToBounds = YES;
    menu.surface.layer.cornerRadius = 27;
    menu.surface.layer.cornerCurve = kCACornerCurveContinuous;
    menu.surface.layer.borderWidth = 0.75;
    menu.surface.layer.borderColor = [UIColor.whiteColor colorWithAlphaComponent:0.65].CGColor;
    menu.surface.contentView.backgroundColor = [UIColor colorWithWhite:0.94 alpha:0.18];
    [menu addSubview:menu.surface];
    menu.selection = [UIView new];
    menu.selection.backgroundColor = [UIColor colorWithRed:0.04 green:0.30 blue:0.27 alpha:0.83];
    menu.selection.layer.cornerRadius = 19;
    menu.selection.layer.cornerCurve = kCACornerCurveContinuous;
    menu.selection.layer.borderWidth = 0.7;
    menu.selection.layer.borderColor = [UIColor.whiteColor colorWithAlphaComponent:0.35].CGColor;
    menu.selection.alpha = 0;
    [menu.surface.contentView addSubview:menu.selection];
    NSMutableArray *rows = [NSMutableArray arrayWithCapacity:count];
    for (NSUInteger i = 0; i < count; ++i) {
        KS999GlassRow *row = [KS999GlassRow new];
        row.title.text = KS999GlassTitle(KS999GlassString(titles, i));
        row.detail.text = KS999GlassString(details, i);
        row.symbol.image = KS999GlassSymbol(KS999GlassString(symbols, i), 20) ?: KS999GlassSymbol(@"arrow.down.to.line", 20);
        row.accessibilityLabel = row.detail.text.length ? [NSString stringWithFormat:@"%@，%@", row.title.text, row.detail.text] : row.title.text;
        row.accessibilityHint = @"滑动到此项后松手选择";
        [menu.surface.contentView addSubview:row];
        [rows addObject:row];
    }
    menu.rows = rows;
    menu.accessibilityElements = rows;
    menu.feedback = [UISelectionFeedbackGenerator new];
    [menu.feedback prepare];
    KS999GlassObserve(menu, @selector(environmentChanged:));
    [anchor.window addSubview:menu];
    [menu setNeedsLayout]; [menu layoutIfNeeded];
    BOOL reduce = UIAccessibilityIsReduceMotionEnabled();
    menu.alpha = 0;
    menu.surface.transform = reduce ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.86, 0.86);
    [UIView animateWithDuration:reduce ? 0.14 : 0.34 delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0.4
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        menu.alpha = 1; menu.surface.transform = CGAffineTransformIdentity;
    } completion:nil];
    if (UIAccessibilityIsVoiceOverRunning()) UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, rows.firstObject);
    return menu;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.placing || self.closing || !self.window) return;
    self.placing = YES;
    CGRect safe = KS999GlassSafeRect(self.window);
    CGFloat height = self.rows.count * KS999GlassRowHeight + KS999GlassPadding * 2;
    if (safe.size.width < 120 || safe.size.height < height) {
        self.placing = NO; [self dismissAnimated:NO]; return;
    }
    CGRect frame = KS999GlassPlace(CGSizeMake(MIN(186, safe.size.width), height), [self.anchor currentRect], safe, YES);
    if (!CGRectEqualToRect(self.frame, frame)) self.frame = frame;
    self.surface.bounds = self.bounds;
    self.surface.center = CGPointMake(self.bounds.size.width / 2, self.bounds.size.height / 2);
    self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:27].CGPath;
    for (NSUInteger i = 0; i < self.rows.count; ++i) {
        self.rows[i].frame = CGRectMake(7, 7 + i * KS999GlassRowHeight, self.bounds.size.width - 14, KS999GlassRowHeight);
    }
    if (self.selectedIndex != NSNotFound) self.selection.frame = [self selectionRect:self.selectedIndex];
    self.placing = NO;
}
- (CGRect)selectionRect:(NSInteger)index {
    return CGRectMake(7, 10 + index * KS999GlassRowHeight, self.bounds.size.width - 14, 44);
}
- (void)selectIndex:(NSInteger)index {
    if (index == self.selectedIndex) return;
    NSInteger previous = self.selectedIndex;
    self.selectedIndex = index;
    BOOL reduce = UIAccessibilityIsReduceMotionEnabled();
    if (index != NSNotFound && previous == NSNotFound) self.selection.frame = [self selectionRect:index];
    [UIView animateWithDuration:reduce ? 0.1 : 0.29 delay:0 usingSpringWithDamping:0.78 initialSpringVelocity:0.3
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.selection.alpha = index == NSNotFound ? 0 : 1;
        if (index != NSNotFound) self.selection.frame = [self selectionRect:index];
        [self.rows enumerateObjectsUsingBlock:^(KS999GlassRow *row, NSUInteger i, BOOL *stop) { (void)stop; [row setChosen:(NSInteger)i == index]; }];
    } completion:nil];
    if (index != NSNotFound && previous != NSNotFound) { [self.feedback selectionChanged]; [self.feedback prepare]; }
}
- (NSInteger)trackPoint:(CGPoint)point {
    if (!KS999GlassMain()) return NSNotFound;
    if (self.closing || !self.window || self.window != self.anchor.window || self.anchor.button.window != self.window) {
        [self selectIndex:NSNotFound]; return NSNotFound;
    }
    // 命中只读稳定的外容器，不读正在弹出的 surface/presentationLayer。
    CGPoint local = [self convertPoint:point fromView:self.window];
    NSInteger index = NSNotFound;
    if (!CGRectContainsPoint(self.anchor.rect, point) && isfinite(local.x) && isfinite(local.y) &&
        [[UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:27] containsPoint:local] &&
        local.y >= 7 && local.y < self.bounds.size.height - 7) {
        NSInteger candidate = (NSInteger)floor((local.y - 7) / KS999GlassRowHeight);
        if (candidate >= 0 && candidate < (NSInteger)self.rows.count) index = candidate;
    }
    [self selectIndex:index];
    return index;
}
- (void)dismissAnimated:(BOOL)animated {
    if (!KS999GlassMain() || self.closing) return;
    self.closing = YES;
    self.selectedIndex = NSNotFound;
    self.feedback = nil;
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (!animated || !self.window) { [self removeFromSuperview]; return; }
    BOOL reduce = UIAccessibilityIsReduceMotionEnabled();
    [UIView animateWithDuration:reduce ? 0.12 : 0.18 delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.alpha = 0;
        if (!reduce) self.surface.transform = CGAffineTransformMakeScale(0.86, 0.86);
    } completion:^(BOOL finished) { (void)finished; [self removeFromSuperview]; }];
}
- (void)environmentChanged:(NSNotification *)note {
    if (UIAccessibilityIsReduceMotionEnabled()) { [self.surface.layer removeAllAnimations]; self.surface.transform = CGAffineTransformIdentity; }
    for (KS999GlassRow *row in self.rows) {
        row.title.font = KS999GlassFont(15.5, UIFontWeightSemibold, 18);
        row.detail.font = KS999GlassFont(12.5, UIFontWeightMedium, 15);
        [row setNeedsLayout];
    }
    [self setNeedsLayout];
}
- (void)safeAreaInsetsDidChange { [super safeAreaInsetsDidChange]; [self setNeedsLayout]; }
- (void)traitCollectionDidChange:(UITraitCollection *)previous { [super traitCollectionDidChange:previous]; [self setNeedsLayout]; }
- (void)setFrame:(CGRect)frame {
    [super setFrame:frame];
    if (self.anchor && !CGRectEqualToRect(self.anchor.windowBounds, self.anchor.window.bounds)) [self setNeedsLayout];
}
- (void)setCenter:(CGPoint)center {
    [super setCenter:center];
    if (self.anchor && !CGRectEqualToRect(self.anchor.windowBounds, self.anchor.window.bounds)) [self setNeedsLayout];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) self.attached = YES;
    else if (self.attached) {
        self.closing = YES; self.selectedIndex = NSNotFound; self.feedback = nil;
        [self.layer removeAllAnimations]; [self.surface.layer removeAllAnimations];
        [NSNotificationCenter.defaultCenter removeObserver:self];
    }
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
@end

typedef NS_ENUM(NSUInteger, KS999GlassHUDPhase) {
    KS999GlassHUDActive, KS999GlassHUDFinished, KS999GlassHUDClosing
};

@interface KS999GlassHUD ()
@property (nonatomic, strong) KS999GlassAnchor *anchor;
@property (nonatomic, strong) UIView *disk;
@property (nonatomic, strong) UIVisualEffectView *diskBlur;
@property (nonatomic, strong) CAShapeLayer *track;
@property (nonatomic, strong) CAShapeLayer *ring;
@property (nonatomic, strong) UIImageView *status;
@property (nonatomic, strong) UIControl *cancelButton;
@property (nonatomic, strong) UIView *message;
@property (nonatomic, strong) UIVisualEffectView *messageBlur;
@property (nonatomic, strong) UILabel *messageLabel;
@property (nonatomic, copy, nullable) void (^cancelAction)(void);
@property (nonatomic) KS999GlassHUDPhase phase;
@property (nonatomic) KS999GlassResult result;
@property (nonatomic) NSUInteger done;
@property (nonatomic) NSUInteger total;
@property (nonatomic) NSUInteger finishToken;
@property (nonatomic) BOOL attached;
@property (nonatomic) BOOL placing;
- (void)placeContents;
- (void)refreshRing;
@end

@implementation KS999GlassHUD
+ (instancetype)showAtButton:(UIView *)button cancel:(void (^)(void))cancel {
    if (!KS999GlassMain()) return nil;
    KS999GlassAnchor *anchor = [KS999GlassAnchor anchorAtButton:button];
    if (!anchor) return nil;
    CGRect safe = KS999GlassSafeRect(anchor.window);
    if (safe.size.width < 48 || safe.size.height < 48) return nil;
    KS999GlassHUD *hud = [[self alloc] initWithFrame:CGRectZero];
    hud.anchor = anchor;
    hud.cancelAction = cancel;
    hud.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin;
    hud.disk = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 48, 48)];
    hud.disk.userInteractionEnabled = NO;
    hud.disk.layer.shadowColor = UIColor.blackColor.CGColor;
    hud.disk.layer.shadowOpacity = 0.20;
    hud.disk.layer.shadowRadius = 7;
    hud.disk.layer.shadowOffset = CGSizeMake(0, 2);
    hud.diskBlur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    hud.diskBlur.frame = hud.disk.bounds;
    hud.diskBlur.layer.cornerRadius = 24;
    hud.diskBlur.clipsToBounds = YES;
    hud.diskBlur.contentView.backgroundColor = [UIColor colorWithRed:0.04 green:0.14 blue:0.15 alpha:0.30];
    hud.diskBlur.layer.borderColor = [UIColor.whiteColor colorWithAlphaComponent:0.35].CGColor;
    hud.diskBlur.layer.borderWidth = 0.75;
    [hud.disk addSubview:hud.diskBlur];
    hud.track = [CAShapeLayer layer]; hud.ring = [CAShapeLayer layer];
    UIBezierPath *path = [UIBezierPath bezierPathWithArcCenter:CGPointMake(24, 24) radius:20
                                                startAngle:-M_PI_2 endAngle:M_PI_2 * 3 clockwise:YES];
    for (CAShapeLayer *layer in @[hud.track, hud.ring]) {
        layer.frame = hud.disk.bounds;
        layer.path = path.CGPath;
        layer.fillColor = UIColor.clearColor.CGColor;
        layer.lineWidth = 2.8;
        layer.lineCap = kCALineCapRound;
        [hud.disk.layer addSublayer:layer];
    }
    hud.track.strokeColor = [UIColor.whiteColor colorWithAlphaComponent:0.22].CGColor;
    hud.ring.strokeColor = KS999GlassOrange().CGColor;
    hud.status = [[UIImageView alloc] initWithFrame:CGRectMake(14, 14, 20, 20)];
    hud.status.contentMode = UIViewContentModeScaleAspectFit;
    [hud.disk addSubview:hud.status];
    [hud addSubview:hud.disk];
    // 让同一图标依次呈现取消、结算中和最终结果，独立触区不参与缩放。
    hud.status.image = cancel ? KS999GlassSymbol(@"xmark", 17) : nil;
    hud.status.tintColor = UIColor.whiteColor;
    hud.cancelButton = [UIControl new];
    hud.cancelButton.isAccessibilityElement = YES;
    hud.cancelButton.accessibilityTraits = UIAccessibilityTraitButton | UIAccessibilityTraitUpdatesFrequently;
    hud.cancelButton.accessibilityLabel = @"取消保存";
    hud.cancelButton.accessibilityHint = @"停止本次保存";
    hud.cancelButton.enabled = cancel != nil;
    hud.cancelButton.hidden = cancel == nil;
    [hud.cancelButton addTarget:hud action:@selector(cancelPressed:) forControlEvents:UIControlEventTouchUpInside];
    [hud addSubview:hud.cancelButton];
    hud.disk.isAccessibilityElement = cancel == nil;
    hud.disk.accessibilityLabel = @"正在保存";
    hud.disk.accessibilityTraits = UIAccessibilityTraitUpdatesFrequently;
    hud.message = [UIView new];
    hud.message.userInteractionEnabled = NO;
    hud.message.layer.shadowColor = UIColor.blackColor.CGColor;
    hud.message.layer.shadowOpacity = 0.12;
    hud.message.layer.shadowRadius = 7;
    hud.message.layer.shadowOffset = CGSizeMake(0, 2);
    hud.messageBlur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    hud.messageBlur.clipsToBounds = YES;
    hud.messageBlur.layer.borderWidth = 0.75;
    hud.messageBlur.layer.borderColor = [UIColor.whiteColor colorWithAlphaComponent:0.35].CGColor;
    hud.messageBlur.contentView.backgroundColor = [UIColor colorWithRed:0.04 green:0.16 blue:0.16 alpha:0.30];
    hud.messageLabel = [UILabel new];
    hud.messageLabel.font = KS999GlassFont(13.5, UIFontWeightSemibold, 19);
    hud.messageLabel.textColor = UIColor.whiteColor;
    hud.messageLabel.numberOfLines = 0;
    hud.messageLabel.textAlignment = NSTextAlignmentCenter;
    hud.messageLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [hud.messageBlur.contentView addSubview:hud.messageLabel];
    [hud.message addSubview:hud.messageBlur];
    [hud addSubview:hud.message];
    hud.message.hidden = YES;
    KS999GlassObserve(hud, @selector(environmentChanged:));
    [anchor.window addSubview:hud];
    [hud placeContents]; [hud refreshRing];
    BOOL reduce = UIAccessibilityIsReduceMotionEnabled();
    hud.alpha = 0;
    hud.disk.transform = reduce ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.80, 0.80);
    [UIView animateWithDuration:reduce ? 0.14 : 0.30 delay:0 usingSpringWithDamping:0.80 initialSpringVelocity:0.3
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        hud.alpha = 1; hud.disk.transform = CGAffineTransformIdentity;
    } completion:nil];
    return hud;
}

- (void)placeContents {
    if (self.placing || self.phase == KS999GlassHUDClosing || !self.window) return;
    self.placing = YES;
    CGRect safe = KS999GlassSafeRect(self.window);
    if (safe.size.width < 48 || safe.size.height < 48) {
        self.placing = NO; [self dismissAnimated:NO]; return;
    }
    CGRect sourceAnchor = [self.anchor currentRect];
    CGRect circle = KS999GlassPlace(CGSizeMake(48, 48), sourceAnchor, safe, NO);
    BOOL finished = self.phase == KS999GlassHUDFinished;
    BOOL hasMessage = finished || self.total > 1;
    self.message.hidden = !hasMessage;
    if (!finished && hasMessage) {
        self.messageLabel.text = [NSString stringWithFormat:@"%lu / %lu", (unsigned long)self.done, (unsigned long)self.total];
        self.messageLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleSubheadline]
                                 scaledFontForFont:[UIFont monospacedDigitSystemFontOfSize:13.5 weight:UIFontWeightSemibold] maximumPointSize:19];
    } else if (finished) self.messageLabel.font = KS999GlassFont(13.5, UIFontWeightSemibold, 19);
    CGRect bubble = CGRectNull;
    if (hasMessage) {
        CGFloat leftRoom = MAX(0, CGRectGetMinX(circle) - CGRectGetMinX(safe) - 8);
        CGFloat rightRoom = MAX(0, CGRectGetMaxX(safe) - CGRectGetMaxX(circle) - 8);
        if (CGRectGetMinX(circle) >= CGRectGetMaxX(sourceAnchor))
            leftRoom = MIN(leftRoom, MAX(0, CGRectGetMinX(circle) - CGRectGetMaxX(sourceAnchor) - 8));
        if (CGRectGetMaxX(circle) <= CGRectGetMinX(sourceAnchor))
            rightRoom = MIN(rightRoom, MAX(0, CGRectGetMinX(sourceAnchor) - CGRectGetMaxX(circle) - 8));
        BOOL left = leftRoom >= (finished ? 80 : 52) || leftRoom >= rightRoom;
        CGFloat room = left ? leftRoom : rightRoom;
        BOOL vertical = room < 48;
        CGFloat maximumWidth = MIN(230, vertical ? safe.size.width : room);
        CGFloat above = CGRectGetMinY(circle) - CGRectGetMinY(safe) - 8;
        CGFloat below = CGRectGetMaxY(safe) - CGRectGetMaxY(circle) - 8;
        BOOL upwards = above >= below;
        CGFloat maximumHeight = vertical ? MAX(32, upwards ? above : below) : safe.size.height;
        CGSize fit = [self.messageLabel sizeThatFits:CGSizeMake(MAX(1, maximumWidth - 24), CGFLOAT_MAX)];
        CGFloat width = MIN(maximumWidth, MAX(48, ceil(fit.width) + 24));
        CGFloat height = MIN(maximumHeight, MAX(32, ceil(fit.height) + 16));
        if (vertical) {
            bubble = CGRectMake(CGRectGetMidX(circle) - width / 2,
                                upwards ? CGRectGetMinY(circle) - 8 - height : CGRectGetMaxY(circle) + 8, width, height);
        } else {
            bubble = CGRectMake(left ? CGRectGetMinX(circle) - 8 - width : CGRectGetMaxX(circle) + 8,
                                CGRectGetMidY(circle) - height / 2, width, height);
        }
        bubble = KS999GlassClampRect(bubble, safe);
    }
    CGRect unionRect = hasMessage ? CGRectUnion(circle, bubble) : circle;
    if (!CGRectEqualToRect(self.frame, unionRect)) self.frame = unionRect;
    CGRect localCircle = CGRectOffset(circle, -unionRect.origin.x, -unionRect.origin.y);
    // 不用带 transform 的 frame 做布局，进出动画不会挪动取消命中区。
    self.disk.bounds = CGRectMake(0, 0, 48, 48);
    self.disk.center = CGPointMake(CGRectGetMidX(localCircle), CGRectGetMidY(localCircle));
    self.diskBlur.frame = self.disk.bounds;
    self.disk.layer.shadowPath = [UIBezierPath bezierPathWithOvalInRect:self.disk.bounds].CGPath;
    self.cancelButton.frame = localCircle;
    if (hasMessage) {
        CGRect localBubble = CGRectOffset(bubble, -unionRect.origin.x, -unionRect.origin.y);
        self.message.bounds = (CGRect){CGPointZero, localBubble.size};
        self.message.center = CGPointMake(CGRectGetMidX(localBubble), CGRectGetMidY(localBubble));
        self.messageBlur.frame = self.message.bounds;
        CGFloat radius = MIN(18, self.message.bounds.size.height / 2);
        self.messageBlur.layer.cornerRadius = radius;
        self.messageBlur.layer.cornerCurve = kCACornerCurveContinuous;
        self.messageLabel.frame = CGRectInset(self.message.bounds, 12, 8);
        self.message.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.message.bounds cornerRadius:radius].CGPath;
    }
    self.placing = NO;
}
- (void)refreshRing {
    BOOL finished = self.phase == KS999GlassHUDFinished;
    BOOL determinate = self.total > 1;
    BOOL reduce = UIAccessibilityIsReduceMotionEnabled();
    // 重复的单视频状态不重启旋转；件数更新从当前呈现值续接。
    if (!finished && !determinate && !reduce && [self.ring animationForKey:@"KS999GlassSpin"]) return;
    CGFloat old = self.ring.presentationLayer ? ((CAShapeLayer *)self.ring.presentationLayer).strokeEnd : self.ring.strokeEnd;
    [self.ring removeAnimationForKey:@"KS999GlassSpin"];
    [self.ring removeAnimationForKey:@"KS999GlassProgress"];
    CGFloat progress = finished ? 1 : (determinate ? (CGFloat)self.done / self.total : 0.26);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    self.ring.transform = CATransform3DIdentity;
    self.ring.strokeEnd = progress;
    self.ring.strokeColor = (finished && self.result == KS999GlassSuccess ? KS999GlassMint() : KS999GlassOrange()).CGColor;
    [CATransaction commit];
    if (self.phase == KS999GlassHUDClosing || UIAccessibilityIsReduceMotionEnabled()) return;
    if (!finished && !determinate) {
        CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
        spin.fromValue = @0; spin.toValue = @(M_PI * 2); spin.duration = 1.05; spin.repeatCount = HUGE_VALF;
        [self.ring addAnimation:spin forKey:@"KS999GlassSpin"];
    } else if (!finished && fabs(old - progress) > 0.001) {
        CABasicAnimation *advance = [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
        advance.fromValue = @(old); advance.toValue = @(progress); advance.duration = 0.22;
        advance.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        [self.ring addAnimation:advance forKey:@"KS999GlassProgress"];
    }
}
- (void)updateDone:(NSUInteger)done total:(NSUInteger)total {
    if (!KS999GlassMain() || self.phase != KS999GlassHUDActive || !self.window) return;
    self.total = total;
    self.done = MIN(done, total);
    NSString *value = total > 1 ? [NSString stringWithFormat:@"已处理 %lu 项，共 %lu 项", (unsigned long)self.done, (unsigned long)total] : @"正在保存";
    self.disk.accessibilityValue = value;
    self.cancelButton.accessibilityValue = value;
    [self placeContents]; [self refreshRing];
}

- (void)cancelPressed:(UIControl *)sender {
    if (sender != self.cancelButton || self.phase != KS999GlassHUDActive || !self.cancelAction) return;
    // 取消只撤回尚未提交的部分；已交给相册的事务仍须等待最终回执。
    void (^action)(void) = self.cancelAction;
    self.cancelAction = nil;
    self.cancelButton.enabled = NO;
    self.cancelButton.hidden = YES;
    self.disk.isAccessibilityElement = YES;
    self.disk.accessibilityLabel = @"正在取消";
    self.disk.accessibilityValue = nil;
    self.status.image = KS999GlassSymbol(@"ellipsis", 16);
    self.status.tintColor = UIColor.whiteColor;
    action();
}
- (void)finishText:(NSString *)text state:(KS999GlassResult)state {
    if (!KS999GlassMain() || self.phase != KS999GlassHUDActive || !self.window) return;
    self.phase = KS999GlassHUDFinished;
    self.result = state >= KS999GlassSuccess && state <= KS999GlassCancelled ? state : KS999GlassFailure;
    self.cancelAction = nil;
    self.cancelButton.enabled = NO;
    self.cancelButton.hidden = YES;
    self.userInteractionEnabled = NO;
    NSString *fallback = self.result == KS999GlassSuccess ? @"已保存到相册" : (self.result == KS999GlassCancelled ? @"已取消" : @"保存失败");
    NSString *message = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    self.messageLabel.text = message.length ? message : fallback;
    NSString *symbol = self.result == KS999GlassSuccess ? @"checkmark" : (self.result == KS999GlassCancelled ? @"xmark" : @"exclamationmark");
    self.status.image = KS999GlassSymbol(symbol, 19);
    self.status.tintColor = self.result == KS999GlassSuccess ? KS999GlassMint() : (self.result == KS999GlassFailure ? KS999GlassOrange() : UIColor.whiteColor);
    self.disk.isAccessibilityElement = YES;
    self.disk.accessibilityTraits = UIAccessibilityTraitStaticText;
    self.disk.accessibilityLabel = self.messageLabel.text;
    self.disk.accessibilityValue = nil;
    [self placeContents]; [self refreshRing];
    BOOL reduce = UIAccessibilityIsReduceMotionEnabled();
    self.message.alpha = 0;
    self.status.transform = reduce ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.75, 0.75);
    [UIView animateWithDuration:reduce ? 0.14 : 0.28 delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0.2
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.alpha = 1; self.disk.transform = CGAffineTransformIdentity;
        self.message.alpha = 1; self.status.transform = CGAffineTransformIdentity;
    } completion:nil];
    UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, self.messageLabel.text);
    NSUInteger token = ++self.finishToken;
    NSTimeInterval hold = self.result == KS999GlassFailure ? 3.5 : 1.9;
    hold += MIN(2.0, self.messageLabel.text.length * 0.025);
    if (UIAccessibilityIsVoiceOverRunning()) hold = MAX(hold, 5.5);
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(hold * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        KS999GlassHUD *strongSelf = weakSelf;
        if (strongSelf && strongSelf.phase == KS999GlassHUDFinished && strongSelf.finishToken == token) [strongSelf dismissAnimated:YES];
    });
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.phase != KS999GlassHUDActive || !self.cancelAction || !self.cancelButton.enabled || self.hidden || self.alpha <= 0.01) return NO;
    CGPoint local = [self.cancelButton convertPoint:point fromView:self];
    return hypot(local.x - 24, local.y - 24) <= 24;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!self.userInteractionEnabled || ![self pointInside:point withEvent:event]) return nil;
    return [self.cancelButton hitTest:[self.cancelButton convertPoint:point fromView:self] withEvent:event];
}
- (void)dismissAnimated:(BOOL)animated {
    if (!KS999GlassMain() || self.phase == KS999GlassHUDClosing) return;
    self.phase = KS999GlassHUDClosing;
    ++self.finishToken;
    self.cancelAction = nil;
    self.cancelButton.enabled = NO;
    self.userInteractionEnabled = NO;
    [self.ring removeAllAnimations];
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (!animated || !self.window) { [self removeFromSuperview]; return; }
    BOOL reduce = UIAccessibilityIsReduceMotionEnabled();
    [UIView animateWithDuration:reduce ? 0.12 : 0.20 delay:0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.alpha = 0;
        if (!reduce) self.disk.transform = CGAffineTransformMakeScale(0.82, 0.82);
    } completion:^(BOOL finished) { (void)finished; [self removeFromSuperview]; }];
}
- (void)layoutSubviews { [super layoutSubviews]; [self placeContents]; }
- (void)environmentChanged:(NSNotification *)note {
    if (self.phase == KS999GlassHUDClosing) return;
    if (UIAccessibilityIsReduceMotionEnabled()) {
        [self.disk.layer removeAllAnimations]; [self.status.layer removeAllAnimations];
        self.disk.transform = CGAffineTransformIdentity; self.status.transform = CGAffineTransformIdentity;
    }
    [self placeContents]; [self refreshRing];
}
- (void)safeAreaInsetsDidChange { [super safeAreaInsetsDidChange]; [self setNeedsLayout]; }
- (void)traitCollectionDidChange:(UITraitCollection *)previous { [super traitCollectionDidChange:previous]; [self setNeedsLayout]; }
- (void)setFrame:(CGRect)frame {
    [super setFrame:frame];
    if (self.anchor && !CGRectEqualToRect(self.anchor.windowBounds, self.anchor.window.bounds)) [self setNeedsLayout];
}
- (void)setCenter:(CGPoint)center {
    [super setCenter:center];
    if (self.anchor && !CGRectEqualToRect(self.anchor.windowBounds, self.anchor.window.bounds)) [self setNeedsLayout];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) self.attached = YES;
    else if (self.attached) {
        self.phase = KS999GlassHUDClosing; ++self.finishToken;
        self.cancelAction = nil; self.cancelButton.enabled = NO;
        [self.layer removeAllAnimations]; [self.disk.layer removeAllAnimations]; [self.ring removeAllAnimations];
        [NSNotificationCenter.defaultCenter removeObserver:self];
    }
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; }
@end
