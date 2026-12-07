#import "KS999BarContrast.h"
#import "KS999Config.h"
#import "KS999ContrastPolicy.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

@interface NSObject (KS999ContrastNative)
- (NSArray *)items;
- (UILabel *)titleLabel;
- (UILabel *)tabSkinLabel;
- (UIViewController *)selectedVC;
@end

static char ks999_contrastStateKey;

@interface KS999TitleContrast : NSObject
@property (nonatomic, strong) UIColor *nativeColor;
@property (nonatomic, copy) NSAttributedString *nativeAttributed;
@property (nonatomic, copy) NSString *nativeText;
@property (nonatomic, strong) UIColor *appliedColor;
@property (nonatomic, copy) NSAttributedString *appliedAttributed;
@property (nonatomic) BOOL white;
@property (nonatomic) BOOL hasChoice;
@end
@implementation KS999TitleContrast
@end

@interface KS999ContrastState : NSObject
@property (nonatomic, strong) NSMapTable<UILabel *, KS999TitleContrast *> *labels;
@property (nonatomic, strong) dispatch_source_t timer;
@property (nonatomic, weak) UIView *canvas;
@property (nonatomic) BOOL sampling;
@property (nonatomic) CFTimeInterval nextSample;
@end
@implementation KS999ContrastState
- (void)dealloc {
    if (_timer) dispatch_source_cancel(_timer);
}
@end

static BOOL ks999_equal(id a, id b) { return a == b || [a isEqual:b]; }

static void ks999_restoreTitle(UILabel *label, KS999TitleContrast *record) {
    if (record.appliedAttributed && ks999_equal(label.attributedText, record.appliedAttributed)) {
        if (record.nativeAttributed) label.attributedText = record.nativeAttributed;
        else label.text = record.nativeText;
    }
    if (record.appliedColor && ks999_equal(label.textColor, record.appliedColor)) label.textColor = record.nativeColor;
    record.appliedColor = nil;
    record.appliedAttributed = nil;
}

static void ks999_restoreTitles(KS999ContrastState *state) {
    for (UILabel *label in state.labels.keyEnumerator) ks999_restoreTitle(label, [state.labels objectForKey:label]);
}

static BOOL ks999_visibleTitleView(UIView *view, UIWindow *window) {
    if (!view || view.window != window) return NO;
    for (UIView *v = view; v; v = v.superview) {
        if (v.hidden || v.alpha <= .01 || v.layer.hidden) return NO;
        if (v == window) return YES;
    }
    return NO;
}

static UIView *ks999_contrastCanvas(KS999KwaiCubeBottomBar *bar) {
    if (!ks999_isBottomBarTransparentEnabled() || UIApplication.sharedApplication.applicationState != UIApplicationStateActive ||
        !ks999_visibleTitleView(bar, bar.window)) return nil;
    KS999KwaiCubeRoot *root = bar.rootVC;
    if (root.boxBarView != bar || root.viewIfLoaded.window != bar.window ||
        ![root respondsToSelector:@selector(selectedVC)]) return nil;
    UINavigationController *navigation = root.navigationController;
    if (navigation.topViewController) {
        BOOL selectedRoot = NO;
        for (UIViewController *vc = root; vc; vc = vc.parentViewController) {
            if (vc == navigation.topViewController) { selectedRoot = YES; break; }
        }
        if (!selectedRoot) return nil;
    }
    for (UIViewController *vc = root; vc; vc = vc.parentViewController) {
        if (vc.presentedViewController.viewIfLoaded.window == bar.window) return nil;
    }
    UIView *canvas = root.selectedVC.viewIfLoaded;
    if (!ks999_visibleTitleView(canvas, bar.window) || canvas == bar || [bar isDescendantOfView:canvas] ||
        !CGAffineTransformIsIdentity(canvas.transform)) return nil;
    return canvas;
}

static NSArray<UILabel *> *ks999_nativeTitles(KS999KwaiCubeBottomBar *bar) {
    Class itemClass = objc_lookUpClass("KSCubeBaseTabBarItem");
    NSMutableArray<UILabel *> *labels = [NSMutableArray arrayWithCapacity:4];
    if (!itemClass || ![bar respondsToSelector:@selector(items)]) return labels;
    NSArray *items = bar.items;
    if (![items isKindOfClass:NSArray.class] || items.count > 8) return labels;
    for (UIView *item in items) {
        // 发布、拍摄、自定义视图与角标仍完全由原生处理。
        if (object_getClass(item) != itemClass || ![item isDescendantOfView:bar]) continue;
        SEL names[] = {@selector(titleLabel), @selector(tabSkinLabel)};
        for (NSUInteger i = 0; i < 2; i++) {
            if (![item respondsToSelector:names[i]]) continue;
            UILabel *label = i == 0 ? item.titleLabel : item.tabSkinLabel;
            if (![label isKindOfClass:UILabel.class] || ![label isDescendantOfView:item] ||
                !ks999_visibleTitleView(label, bar.window) || label.bounds.size.width < 3 || label.bounds.size.height < 3 ||
                !label.text.length || [labels containsObject:label]) continue;
            [labels addObject:label];
        }
    }
    return labels;
}

static void ks999_adoptNativeTitle(UILabel *label, KS999TitleContrast *record) {
    if (!record.appliedColor || !ks999_equal(label.textColor, record.appliedColor)) record.nativeColor = label.textColor;
    if (!record.appliedAttributed || !ks999_equal(label.attributedText, record.appliedAttributed)) {
        record.nativeAttributed = label.attributedText;
        record.nativeText = label.text;
    }
}

static void ks999_applyTitle(UILabel *label, KS999TitleContrast *record, double luminance) {
    ks999_adoptNativeTitle(label, record);
    BOOL white = ks999_useWhiteTitle(luminance, record.white, record.hasChoice);
    UIColor *color = white ? UIColor.whiteColor : UIColor.blackColor;
    if (record.appliedAttributed && record.white == white && ks999_equal(label.attributedText, record.appliedAttributed) &&
        ks999_equal(label.textColor, record.appliedColor)) return;
    NSMutableAttributedString *text = record.nativeAttributed ? [record.nativeAttributed mutableCopy] :
        [[NSMutableAttributedString alloc] initWithString:record.nativeText ?: @""];
    if (!text.length) return;
    // 保留选中项字体和所有非颜色属性；细描边应对字框内的复杂画面。
    [text addAttributes:@{NSForegroundColorAttributeName:color,
                          NSStrokeColorAttributeName:white ? UIColor.blackColor : UIColor.whiteColor,
                          NSStrokeWidthAttributeName:@(-2.5)} range:NSMakeRange(0, text.length)];
    label.textColor = color;
    label.attributedText = text;
    record.appliedColor = color;
    record.appliedAttributed = text;
    record.white = white;
    record.hasChoice = YES;
}

static BOOL ks999_sampleBackdrop(UIView *canvas, NSArray<UILabel *> *labels, double *luminance) {
    enum { width = 128, height = 12 };
    CGRect region = CGRectNull;
    for (UILabel *label in labels) {
        CGRect frame = [label convertRect:label.bounds toView:canvas];
        if (!isfinite(frame.origin.x) || !isfinite(frame.origin.y)) return NO;
        region = CGRectUnion(region, CGRectInset(frame, -2, -2));
    }
    region = CGRectIntersection(region, canvas.bounds);
    if (CGRectIsNull(region) || CGRectGetWidth(region) < 8 || CGRectGetHeight(region) < 4) return NO;
    UIImage *image = nil;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(width, height), YES, 1);
    @try {
        CGContextRef context = UIGraphicsGetCurrentContext();
        if (!context) return NO;
        CGContextScaleCTM(context, width / CGRectGetWidth(region), height / CGRectGetHeight(region));
        CGContextTranslateCTM(context, -CGRectGetMinX(region), -CGRectGetMinY(region));
        // 只画底栏背后的当前页，不画底栏本身，避免文字参与亮度反馈。
        if (![canvas drawViewHierarchyInRect:canvas.bounds afterScreenUpdates:NO]) return NO;
        image = UIGraphicsGetImageFromCurrentImageContext();
    } @finally { UIGraphicsEndImageContext(); }
    if (!image.CGImage) return NO;
    unsigned char pixels[width * height * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef bitmap = CGBitmapContextCreate(pixels, width, height, 8, width * 4, space,
                                               kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!bitmap) return NO;
    CGContextDrawImage(bitmap, CGRectMake(0, 0, width, height), image.CGImage);
    CGContextRelease(bitmap);
    for (NSUInteger i = 0; i < labels.count; i++) {
        CGRect frame = CGRectIntersection([labels[i] convertRect:labels[i].bounds toView:canvas], region);
        if (CGRectIsNull(frame)) { luminance[i] = NAN; continue; }
        int x0 = (int)floor((CGRectGetMinX(frame) - CGRectGetMinX(region)) * width / CGRectGetWidth(region));
        int x1 = (int)ceil((CGRectGetMaxX(frame) - CGRectGetMinX(region)) * width / CGRectGetWidth(region));
        double total = 0;
        NSUInteger count = 0;
        for (int x = MAX(0, x0); x < MIN(width, x1); x++) {
            for (int y = 0; y < height; y++) {
                const unsigned char *pixel = pixels + (y * width + x) * 4;
                total += ks999_pixelLuminance(pixel[0], pixel[1], pixel[2]);
                count++;
            }
        }
        luminance[i] = count ? total / count : NAN;
    }
    return YES;
}

static void ks999_stopContrast(KS999ContrastState *state) {
    if (state.timer) {
        dispatch_source_cancel(state.timer);
        state.timer = nil;
    }
    ks999_restoreTitles(state);
    [state.labels removeAllObjects];
    state.canvas = nil;
    state.nextSample = 0;
}

static void ks999_refreshContrast(KS999KwaiCubeBottomBar *bar, KS999ContrastState *state) {
    if (state.sampling) return;
    UIView *canvas = ks999_contrastCanvas(bar);
    if (!canvas) { ks999_stopContrast(state); return; }
    if (state.canvas != canvas) {
        state.canvas = canvas;
        state.nextSample = 0;
        for (UILabel *label in state.labels.keyEnumerator) [state.labels objectForKey:label].hasChoice = NO;
    }
    state.sampling = YES;
    @try {
        @autoreleasepool {
            NSArray<UILabel *> *labels = ks999_nativeTitles(bar);
            if (!labels.count || labels.count > 8) { ks999_stopContrast(state); return; }
            for (UILabel *old in state.labels.keyEnumerator.allObjects) {
                if ([labels containsObject:old]) continue;
                ks999_restoreTitle(old, [state.labels objectForKey:old]);
                [state.labels removeObjectForKey:old];
            }
            double luminance[8];
            for (NSUInteger i = 0; i < 8; i++) luminance[i] = NAN;
            CFTimeInterval now = CACurrentMediaTime();
            if (now >= state.nextSample) {
                ks999_sampleBackdrop(canvas, labels, luminance);
                // 主线程取样限频；一次过慢就主动降低频率，禁止逐帧截取。
                CFTimeInterval duration = CACurrentMediaTime() - now;
                state.nextSample = now + (duration > .028 ? 2.0 : .65);
            }
            if (canvas != ks999_contrastCanvas(bar) || ![labels isEqualToArray:ks999_nativeTitles(bar)]) return;
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            for (NSUInteger i = 0; i < labels.count; i++) {
                UILabel *label = labels[i];
                if (!ks999_visibleTitleView(label, bar.window) || ![label isDescendantOfView:bar]) continue;
                KS999TitleContrast *record = [state.labels objectForKey:label];
                if (!record) {
                    record = [KS999TitleContrast new];
                    [state.labels setObject:record forKey:label];
                }
                ks999_applyTitle(label, record, luminance[i]);
            }
            [CATransaction commit];
        }
    } @finally { state.sampling = NO; }
}

void ks999_prepareBottomBarContrast(KS999KwaiCubeBottomBar *bar) {
    if (!NSThread.isMainThread) return;
    KS999ContrastState *state = objc_getAssociatedObject(bar, &ks999_contrastStateKey);
    if (state && !state.sampling) ks999_restoreTitles(state);
}

void ks999_updateBottomBarContrast(KS999KwaiCubeBottomBar *bar, BOOL eligible) {
    if (!NSThread.isMainThread || !bar) return;
    KS999ContrastState *state = objc_getAssociatedObject(bar, &ks999_contrastStateKey);
    if (!eligible) { if (state) ks999_stopContrast(state); return; }
    if (!ks999_contrastCanvas(bar)) { if (state) ks999_stopContrast(state); return; }
    if (!state) {
        state = [KS999ContrastState new];
        state.labels = [NSMapTable weakToStrongObjectsMapTable];
        objc_setAssociatedObject(bar, &ks999_contrastStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    ks999_refreshContrast(bar, state);
    if (state.timer || !state.labels.count) return;
    __weak KS999KwaiCubeBottomBar *weakBar = bar;
    __weak KS999ContrastState *weakState = state;
    state.timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(state.timer, dispatch_time(DISPATCH_TIME_NOW, 700 * NSEC_PER_MSEC),
                              700 * NSEC_PER_MSEC, 150 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(state.timer, ^{
        KS999ContrastState *current = weakState;
        if (current) ks999_refreshContrast(weakBar, current);
    });
    dispatch_resume(state.timer);
}
