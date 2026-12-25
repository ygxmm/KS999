#import "KS999BarContrast.h"
#import "KS999Config.h"
#import "KS999ContrastPolicy.h"
#import "KS999ViewportNative.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

@interface NSObject (KS999ContrastNative)
- (NSArray *)items;
- (UILabel *)titleLabel;
- (UILabel *)tabSkinLabel;
@end

static char ks999_contrastStateKey;

@interface KS999TitleContrast : NSObject
@property (nonatomic, strong) UIColor *nativeColor;
@property (nonatomic, copy) NSAttributedString *nativeAttributed;
@property (nonatomic, copy) NSString *nativeText;
@property (nonatomic, strong) UIColor *appliedColor;
@property (nonatomic, copy) NSAttributedString *appliedAttributed;
@property (nonatomic, weak) UIControl *item;
@property (nonatomic) KS999TitleTone tone;
@property (nonatomic) BOOL appliedSelected;
@end
@implementation KS999TitleContrast
@end

@interface KS999ContrastState : NSObject
@property (nonatomic, strong) NSMapTable<UILabel *, KS999TitleContrast *> *labels;
@property (nonatomic, strong) dispatch_source_t timer;
@property (nonatomic, weak) UIView *canvas;
@property (nonatomic, weak) KS999KwaiFeaturedTable *pager;
@property (nonatomic) unsigned long long pageIndex;
@property (nonatomic) BOOL sampling;
@property (nonatomic) BOOL pageKnown;
@property (nonatomic) CFTimeInterval nextSample;
@end
@implementation KS999ContrastState
- (void)dealloc {
    if (_timer) dispatch_source_cancel(_timer);
}
@end

static BOOL ks999_equal(id a, id b) { return a == b || [a isEqual:b]; }

// 原生可能复制显示中的富文本只改字体。仅剥离同一标题上仍由我们持有的
// 那几项颜色/描边；原生新写入的颜色、字体和其他排版属性照留。
static NSAttributedString *ks999_nativeRuns(NSAttributedString *current, KS999TitleContrast *record) {
    NSAttributedString *applied = record.appliedAttributed;
    if (!applied || !current.length || current.length != applied.length ||
        ![current.string isEqualToString:applied.string]) return current;
    NSMutableAttributedString *clean = nil;
    NSAttributedStringKey keys[] = {NSStrokeWidthAttributeName, NSStrokeColorAttributeName, NSForegroundColorAttributeName};
    for (NSUInteger i = 0; i < sizeof(keys) / sizeof(keys[0]); ++i) {
        NSAttributedStringKey key = keys[i];
        id written = [applied attribute:key atIndex:0 effectiveRange:NULL];
        for (NSUInteger pos = 0; pos < current.length; ) {
            NSRange run;
            id value = [current attribute:key atIndex:pos effectiveRange:&run];
            pos = NSMaxRange(run);
            if (!value || !ks999_equal(value, written)) continue;
            if (!clean) clean = [current mutableCopy];
            [clean removeAttribute:key range:run];
            [record.nativeAttributed enumerateAttribute:key inRange:run options:0
                usingBlock:^(id original, NSRange range, BOOL *stop) {
                    if (original) [clean addAttribute:key value:original range:range];
                }];
        }
    }
    return clean ?: current;
}

static void ks999_restoreTitle(UILabel *label, KS999TitleContrast *record) {
    if (!record.appliedAttributed) return;
    NSAttributedString *current = label.attributedText;
    BOOL ownsColor = record.appliedColor && ks999_equal(label.textColor, record.appliedColor);
    BOOL same = ks999_equal(current, record.appliedAttributed);
    NSAttributedString *clean = same ? record.nativeAttributed : ks999_nativeRuns(current, record);
    // UILabel 重设基础色可能抹掉分段前景色，最后再交还原生富文本。
    if (ownsColor && !ks999_equal(label.textColor, record.nativeColor)) label.textColor = record.nativeColor;
    if (same && !clean) label.text = record.nativeText;
    else if (clean && (same || clean != current || ownsColor)) label.attributedText = clean;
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

// 非精选页没有分页器但仍可采色；精选页的分页器未就绪时则不能使用旧页亮度。
static BOOL ks999_contrastPager(KS999KwaiCubeBottomBar *bar, UIView *canvas, KS999KwaiFeaturedTable **result) {
    *result = nil;
    KS999KwaiSlideBrowse *page = (id)bar.rootVC.selectedVC;
    if (page.viewIfLoaded != canvas) return NO;
    if (![page isKindOfClass:objc_lookUpClass("KSGRTabBarFeaturedBrowseViewController")]) return YES;
    if (![page respondsToSelector:@selector(tableView)]) return NO;
    KS999KwaiFeaturedTable *pager = (id)page.tableView;
    if (![pager isKindOfClass:objc_lookUpClass("KSGRBrowseTableView")] ||
        ![pager respondsToSelector:@selector(currentIndex)] || pager.window != bar.window ||
        ![pager isDescendantOfView:canvas]) return NO;
    *result = pager;
    return YES;
}

static BOOL ks999_pagerMoving(KS999KwaiFeaturedTable *pager) {
    if (!pager) return NO;
    if (pager.tracking || pager.dragging || pager.decelerating ||
        ([pager respondsToSelector:@selector(isRepositioning)] && pager.isRepositioning) ||
        ([pager respondsToSelector:@selector(isFastAnimation)] && pager.isFastAnimation)) return YES;
    // 程序翻页时属性值可能已到终点，而屏上渲染的仍是过渡帧。
    CALayer *display = pager.layer.presentationLayer;
    return display && fabs(CGRectGetMinY(display.bounds) - CGRectGetMinY(pager.bounds)) > 1;
}

static NSArray<UILabel *> *ks999_nativeTitles(KS999KwaiCubeBottomBar *bar, UIControl *__strong *owners) {
    Class itemClass = objc_lookUpClass("KSCubeBaseTabBarItem");
    NSMutableArray<UILabel *> *labels = [NSMutableArray arrayWithCapacity:4];
    if (!itemClass || ![bar respondsToSelector:@selector(items)]) return labels;
    NSArray *items = bar.items;
    if (![items isKindOfClass:NSArray.class] || items.count > 8) return labels;
    for (UIControl *item in items) {
        // 发布、拍摄、自定义视图与角标仍完全由原生处理。
        if (object_getClass(item) != itemClass || ![item isKindOfClass:UIControl.class] ||
            ![item isDescendantOfView:bar]) continue;
        SEL names[] = {@selector(titleLabel), @selector(tabSkinLabel)};
        for (NSUInteger i = 0; i < 2; i++) {
            if (![item respondsToSelector:names[i]]) continue;
            UILabel *label = i == 0 ? item.titleLabel : item.tabSkinLabel;
            if (![label isKindOfClass:UILabel.class] || ![label isDescendantOfView:item] ||
                !ks999_visibleTitleView(label, bar.window) || label.bounds.size.width < 3 || label.bounds.size.height < 3 ||
                !label.text.length || [labels containsObject:label]) continue;
            if (labels.count == 8) return nil;
            owners[labels.count] = item;
            [labels addObject:label];
        }
    }
    return labels;
}

static void ks999_adoptNativeTitle(UILabel *label, KS999TitleContrast *record) {
    if (!record.appliedColor || !ks999_equal(label.textColor, record.appliedColor)) record.nativeColor = label.textColor;
    if (!record.appliedAttributed || !ks999_equal(label.attributedText, record.appliedAttributed)) {
        record.nativeAttributed = ks999_nativeRuns(label.attributedText, record);
        record.nativeText = label.text;
    }
}

static void ks999_applyTitle(UILabel *label, KS999TitleContrast *record, BOOL sampled, double luminance) {
    // 采样状态先提交。同色免写、仅切换选中项、只做布局是三件不同的事。
    KS999TitleTone tone = record.tone;
    if (sampled) {
        tone = ks999_observeTitle(tone, luminance);
        record.tone = tone;
    }
    if (!tone.hasChoice) {
        ks999_restoreTitle(label, record);
        return;
    }
    BOOL selected = record.item.isSelected;
    CGFloat gray = ks999_titleGray(tone, selected);
    UIColor *color = selected ? (tone.white ? UIColor.whiteColor : UIColor.blackColor)
                              : [UIColor colorWithWhite:gray alpha:1];
    if (record.appliedAttributed && record.appliedSelected == selected &&
        ks999_equal(color, record.appliedColor) && ks999_equal(label.textColor, record.appliedColor) &&
        ks999_equal(label.attributedText, record.appliedAttributed)) return;
    ks999_adoptNativeTitle(label, record);
    NSMutableAttributedString *text = record.nativeAttributed ? [record.nativeAttributed mutableCopy] :
        [[NSMutableAttributedString alloc] initWithString:record.nativeText ?: @""];
    if (!text.length) return;
    // 保持原字体和点按区域；比旧版全不透明反色描边更轻。
    UIColor *edge = [UIColor colorWithWhite:tone.white ? 0 : 1 alpha:selected ? .64 : .52];
    [text addAttributes:@{NSForegroundColorAttributeName:color,
                          NSStrokeColorAttributeName:edge,
                          NSStrokeWidthAttributeName:selected ? @(-1.8) : @(-1.3)} range:NSMakeRange(0, text.length)];
    label.textColor = color;
    label.attributedText = text;
    record.appliedColor = color;
    record.appliedAttributed = text;
    record.appliedSelected = selected;
}

static BOOL ks999_sampleBackdrop(UIView *canvas, NSArray<UILabel *> *labels, double *luminance) {
    enum { width = 128, height = 12 };
    CGRect region = CGRectNull, frames[8];
    if (!labels.count || labels.count > 8) return NO;
    for (NSUInteger i = 0; i < labels.count; ++i) {
        UILabel *label = labels[i];
        CGRect frame = [label convertRect:label.bounds toView:canvas];
        if (!isfinite(frame.origin.x) || !isfinite(frame.origin.y) || !isfinite(frame.size.width) ||
            !isfinite(frame.size.height) || CGRectIsEmpty(frame)) return NO;
        frames[i] = frame;
        region = CGRectUnion(region, CGRectInset(frame, -2, -2));
    }
    region = CGRectIntersection(region, canvas.bounds);
    if (CGRectIsNull(region) || CGRectGetWidth(region) < 8 || CGRectGetHeight(region) < 4) return NO;
    // 直接在小位图上画，省掉创建 UIImage 后再次转绘；只采当前页面，不含底栏。
    unsigned char pixels[width * height * 4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!space) return NO;
    CGContextRef bitmap = CGBitmapContextCreate(pixels, width, height, 8, width * 4, space,
                                               kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!bitmap) return NO;
    CGFloat sx = width / CGRectGetWidth(region), sy = height / CGRectGetHeight(region);
    CGContextTranslateCTM(bitmap, 0, height);
    CGContextScaleCTM(bitmap, sx, -sy);
    CGContextTranslateCTM(bitmap, -CGRectGetMinX(region), -CGRectGetMinY(region));
    UIGraphicsPushContext(bitmap);
    @try {
        if (![canvas drawViewHierarchyInRect:canvas.bounds afterScreenUpdates:NO]) return NO;
    } @finally {
        UIGraphicsPopContext();
        CGContextRelease(bitmap);
    }
    for (NSUInteger i = 0; i < labels.count; ++i) {
        CGRect frame = CGRectIntersection(frames[i], region);
        if (CGRectIsEmpty(frame)) continue;
        int x0 = MAX(0, (int)floor((CGRectGetMinX(frame) - CGRectGetMinX(region)) * sx));
        int x1 = MIN(width, (int)ceil((CGRectGetMaxX(frame) - CGRectGetMinX(region)) * sx));
        int y0 = MAX(0, (int)floor((CGRectGetMinY(frame) - CGRectGetMinY(region)) * sy));
        int y1 = MIN(height, (int)ceil((CGRectGetMaxY(frame) - CGRectGetMinY(region)) * sy));
        if (x1 <= x0 || y1 <= y0) continue;
        luminance[i] = ks999_titleBackdrop(pixels + (y0 * width + x0) * 4, width * 4, x1 - x0, y1 - y0);
    }
    return YES;
}

static void ks999_resetTitleState(KS999ContrastState *state) {
    ks999_restoreTitles(state);
    [state.labels removeAllObjects];
    state.pager = nil;
    state.pageIndex = 0;
    state.pageKnown = NO;
    state.nextSample = 0;
}

static void ks999_stopContrast(KS999ContrastState *state) {
    if (state.timer) {
        dispatch_source_cancel(state.timer);
        state.timer = nil;
    }
    state.canvas = nil;
    ks999_resetTitleState(state);
}

static void ks999_refreshContrast(KS999KwaiCubeBottomBar *bar, KS999ContrastState *state) {
    if (state.sampling) return;
    state.sampling = YES;
    @try {
        @autoreleasepool {
            UIView *canvas = ks999_contrastCanvas(bar);
            if (!canvas) { ks999_stopContrast(state); return; }
            if (state.canvas != canvas) {
                state.canvas = canvas;
                ks999_resetTitleState(state);
            }
            KS999KwaiFeaturedTable *pager = nil;
            if (!ks999_contrastPager(bar, canvas, &pager)) { ks999_resetTitleState(state); return; }
            if (ks999_pagerMoving(pager)) return;
            // 只在滚动结束后认领页码；同页回弹保留样式，跨页不等旧页的采色冷却。
            unsigned long long index = pager.currentIndex;
            if (state.pageKnown && (pager != state.pager || index != state.pageIndex)) ks999_resetTitleState(state);
            if (state.canvas != canvas) return;
            state.pager = pager;
            state.pageIndex = index;
            state.pageKnown = YES;
            UIControl *owners[8] = {nil};
            NSArray<UILabel *> *labels = ks999_nativeTitles(bar, owners);
            if (!labels.count) { ks999_stopContrast(state); return; }
            for (UILabel *old in state.labels.keyEnumerator.allObjects) {
                if ([labels containsObject:old]) continue;
                ks999_restoreTitle(old, [state.labels objectForKey:old]);
                [state.labels removeObjectForKey:old];
            }
            double luminance[8];
            for (NSUInteger i = 0; i < 8; i++) luminance[i] = NAN;
            CFTimeInterval now = CACurrentMediaTime();
            BOOL sampled = NO;
            if (now >= state.nextSample) {
                sampled = YES;
                ks999_sampleBackdrop(canvas, labels, luminance);
                CFTimeInterval duration = CACurrentMediaTime() - now;
                if (state.canvas != canvas) return;
                state.nextSample = now + (duration > .028 ? 2.0 : .65);
                // 画面取样可能触发同步布局。复核页、按钮、标签后才能提交。
                UIControl *after[8] = {nil};
                KS999KwaiFeaturedTable *current = nil;
                if (canvas != ks999_contrastCanvas(bar) || !ks999_contrastPager(bar, canvas, &current) ||
                    pager != current || ks999_pagerMoving(pager) || index != pager.currentIndex ||
                    ![labels isEqualToArray:ks999_nativeTitles(bar, after)]) return;
                for (NSUInteger i = 0; i < labels.count; i++) if (owners[i] != after[i]) return;
            }
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            @try {
                for (NSUInteger i = 0; i < labels.count; i++) {
                    UILabel *label = labels[i];
                    if (state.canvas != canvas || !ks999_visibleTitleView(label, bar.window) ||
                        ![label isDescendantOfView:owners[i]] || ![owners[i] isDescendantOfView:bar]) continue;
                    KS999TitleContrast *record = [state.labels objectForKey:label];
                    if (!record || record.item != owners[i]) {
                        if (record) ks999_restoreTitle(label, record);
                        record = [KS999TitleContrast new];
                        record.item = owners[i];
                        [state.labels setObject:record forKey:label];
                    }
                    ks999_applyTitle(label, record, sampled, luminance[i]);
                }
            } @finally { [CATransaction commit]; }
        }
    } @finally { state.sampling = NO; }
}

// 复用滚动结束后已有的视口更新。只唤醒已接管且页码变化的底栏，
// 不创建第二个计时器，也不把旧回调的页码、文字或颜色带入当前页。
void ks999_refreshSettledTitles(KS999KwaiCubeBottomBar *bar) {
    if (!NSThread.isMainThread || !bar) return;
    KS999ContrastState *state = objc_getAssociatedObject(bar, &ks999_contrastStateKey);
    if (!state.timer || state.sampling) return;
    KS999KwaiFeaturedTable *pager = state.pager;
    if (state.pageKnown && (!pager || pager.currentIndex == state.pageIndex)) return;
    ks999_refreshContrast(bar, state);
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
    if (state.timer || !state.canvas || state.sampling) return;
    __weak KS999KwaiCubeBottomBar *weakBar = bar;
    __weak KS999ContrastState *weakState = state;
    state.timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(state.timer, dispatch_time(DISPATCH_TIME_NOW, 700 * NSEC_PER_MSEC),
                              700 * NSEC_PER_MSEC, 150 * NSEC_PER_MSEC);
    __weak dispatch_source_t weakTimer = state.timer;
    dispatch_source_set_event_handler(state.timer, ^{
        KS999ContrastState *current = weakState;
        if (current.timer && current.timer == weakTimer) ks999_refreshContrast(weakBar, current);
    });
    dispatch_resume(state.timer);
}
