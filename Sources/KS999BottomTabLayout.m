#import "KS999BottomTabLayout.h"
#import "KS999BottomTabPolicy.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <math.h>
#include <string.h>

@interface KS999KwaiCubeBottomBar (KS999TabInsets)
- (UIEdgeInsets)contentEdgeInsets;
@end

// 每个按钮只记录自己修改过的字段。系统仍负责高度、纵向位置、图标、角标和手势。
@interface KS999TabLease : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic) BOOL masked, moved, resized;
@property (nonatomic) NSUInteger nativeCount;
@property (nonatomic) CGFloat originalAlpha, originalX, originalWidth, appliedX, appliedWidth;
@end
@implementation KS999TabLease
@end

typedef NSMapTable<UIControl *, KS999TabLease *> KS999TabLeases;
static char ks999_tabLeasesKey;

static BOOL TabNear(CGFloat a, CGFloat b) { return fabs(a - b) < .001; }

// 不写原生 hidden / userInteractionEnabled，两者都可能被业务重复写入同值。
// 选用可精确表示、低于 UIKit 命中阈值和显示量化精度的值，区别于原生淡出到 0。
static const CGFloat TabMaskAlpha = 1.0 / 65536.0;

static BOOL TabNativeVisible(UIControl *item, KS999TabLease *lease) {
    if (item.hidden) return NO;
    CGFloat alpha = item.alpha;
    if (lease.masked && alpha == TabMaskAlpha) alpha = lease.originalAlpha;
    return isfinite(alpha) && alpha > .01;
}

BOOL ks999_bottomTabIsNativeVisible(KS999KwaiCubeBottomBar *bar, UIControl *item) {
    KS999TabLeases *leases = objc_getAssociatedObject(bar, &ks999_tabLeasesKey);
    return item.superview == bar && TabNativeVisible(item, [leases objectForKey:item]);
}

// 原生若独立改了位置或宽度，则以最新值为准。只还仍与上次提交相符的字段。
static void TabRelease(KS999KwaiCubeBottomBar *bar, UIControl *item, KS999TabLease *lease) {
    if (!lease || (item.superview && item.superview != bar)) return;
    CGRect bounds = item.bounds;
    CGPoint center = item.center;
    if (lease.resized && TabNear(bounds.size.width, lease.appliedWidth)) {
        bounds.size.width = lease.originalWidth;
        item.bounds = bounds;
    }
    if (lease.moved && TabNear(center.x, lease.appliedX)) {
        center.x = lease.originalX;
        item.center = center;
    }
    if (lease.masked && item.alpha == TabMaskAlpha) item.alpha = lease.originalAlpha;
}

static void TabReleaseAll(KS999KwaiCubeBottomBar *bar, KS999TabLeases *leases) {
    for (UIControl *item in leases.keyEnumerator.allObjects) {
        TabRelease(bar, item, [leases objectForKey:item]);
    }
    [leases removeAllObjects];
}

// 同一物理控件上，新的原生值替代旧基线。布局重入不把已放大的宽度当作原始宽度。
static void TabAdopt(UIControl *item, KS999TabLease *lease) {
    if (lease.masked && item.alpha != TabMaskAlpha) lease.masked = NO;
    if (lease.moved && !TabNear(item.center.x, lease.appliedX)) lease.moved = NO;
    if (lease.resized && !TabNear(item.bounds.size.width, lease.appliedWidth)) lease.resized = NO;
}

static void TabPlace(UIControl *item, KS999TabLease *lease, KS999TabSlot slot) {
    CGRect bounds = item.bounds;
    CGPoint center = item.center;
    CGFloat targetX = slot.x + slot.width * .5;
    if (!TabNear(bounds.size.width, slot.width)) {
        if (!lease.resized) lease.originalWidth = bounds.size.width;
        lease.resized = YES;
        lease.appliedWidth = slot.width;
        bounds.size.width = slot.width;
        item.bounds = bounds;
    }
    if (!TabNear(center.x, targetX)) {
        if (!lease.moved) lease.originalX = center.x;
        lease.moved = YES;
        lease.appliedX = targetX;
        center.x = targetX;
        item.center = center;
    }
}

// 不用屏幕宽度，也不把底部安全区高度算进可点区域。按底栏自己的横向内容范围布局。
static BOOL TabArea(KS999KwaiCubeBottomBar *bar, double *x, double *width) {
    Method method = class_getInstanceMethod(object_getClass(bar), @selector(contentEdgeInsets));
    const char *abi = method ? method_getTypeEncoding(method) : NULL;
    if (!abi || strcmp(abi, "{UIEdgeInsets=dddd}16@0:8") != 0) return NO;
    UIEdgeInsets insets = bar.contentEdgeInsets;
    CGRect bounds = bar.bounds;
    if (CGRectIsEmpty(bounds) || !isfinite(insets.left) || !isfinite(insets.right) ||
        insets.left < 0 || insets.right < 0) return NO;
    *x = CGRectGetMinX(bounds) + insets.left;
    *width = CGRectGetWidth(bounds) - insets.left - insets.right;
    return YES;
}

static BOOL TabApply(KS999KwaiCubeBottomBar *bar, NSArray<UIControl *> *items,
                     NSArray<NSDictionary<NSString *, id> *> *rows, NSSet<NSString *> *hidden,
                     KS999TabLeases *leases) {
    const NSUInteger n = items.count;
    double x, width;
    if (!bar.window || !n || n > 8 || rows.count != n || !TabArea(bar, &x, &width)) return NO;
    // 原生目录收缩为此前的可见集合时，新原生网格可能逐项等于旧插件网格。
    // 只在全组占满当前内容区且换代时接纳，不把新原生格子缩回旧宽度。
    BOOL changed = NO, forward = YES, reverse = YES;
    for (NSUInteger i = 0; i < n && leases.count; ++i) {
        UIControl *item = items[i];
        KS999TabLease *lease = [leases objectForKey:item];
        if (lease && lease.nativeCount != n) changed = YES;
        CGFloat step = width / n;
        if (item.superview != bar || !TabNear(item.bounds.size.width, step)) { forward = reverse = NO; break; }
        forward &= TabNear(item.center.x, x + (i + .5) * step);
        reverse &= TabNear(item.center.x, x + (n - i - .5) * step);
    }
    if (changed && (forward || reverse)) {
        for (UIControl *item in items) {
            KS999TabLease *lease = [leases objectForKey:item];
            lease.moved = NO;
            lease.resized = NO;
        }
    }
    if (!hidden.count || n < 2) return NO;
    // 复用、新目录、换位或换绑，先释放已离开原绑定的按钮，不能把偏好传给同位置的新项。
    for (UIControl *old in leases.keyEnumerator.allObjects) {
        NSUInteger at = [items indexOfObjectIdenticalTo:old];
        KS999TabLease *lease = [leases objectForKey:old];
        if (at != NSNotFound && [lease.identifier isEqualToString:rows[at][@"id"]]) continue;
        TabRelease(bar, old, lease);
        [leases removeObjectForKey:old];
    }
    KS999TabInput inputs[8];
    KS999TabSlot slots[8];
    CGFloat first = NAN, last = NAN;
    for (NSUInteger i = 0; i < n; ++i) {
        UIControl *item = items[i];
        if (item.superview != bar || item.window != bar.window || !item.translatesAutoresizingMaskIntoConstraints ||
            !TabNear(item.layer.anchorPoint.x, .5)) return NO;
        KS999TabLease *lease = [leases objectForKey:item];
        if (lease) TabAdopt(item, lease);
        BOOL nativeHidden = !TabNativeVisible(item, lease);
        inputs[i] = (KS999TabInput){ .navigation = [rows[i][@"navigation"] boolValue],
            .nativeHidden = nativeHidden, .requested = [hidden containsObject:rows[i][@"id"]] };
        if (nativeHidden) continue;
        if (CGRectIsEmpty(item.bounds) || !isfinite(item.bounds.size.width) || !isfinite(item.center.x)) return NO;
        // 保留原生实际从左到右或从右到左的顺序，而不是猜测系统语言。
        last = lease.moved ? lease.originalX : item.center.x;
        if (isnan(first)) first = last;
    }
    if (!ks999_planBottomTabs(inputs, n, x, width, last < first, slots)) return NO;
    for (NSUInteger i = 0; i < n; ++i) {
        UIControl *item = items[i];
        if (item.superview != bar || !bar.window || item.window != bar.window) return NO;
        KS999TabLease *lease = [leases objectForKey:item];
        if (inputs[i].nativeHidden) {
            if (lease) { TabRelease(bar, item, lease); [leases removeObjectForKey:item]; }
            continue;
        }
        // 显示和隐藏两类修改相互切换前，先归还另一类修改。
        if (lease && (slots[i].hide ? (lease.moved || lease.resized) : lease.masked)) {
            TabRelease(bar, item, lease);
            lease = nil;
        }
        if (!lease) {
            lease = [KS999TabLease new];
            lease.identifier = rows[i][@"id"];
            [leases setObject:lease forKey:item];
        }
        lease.nativeCount = n;
        if (slots[i].hide) {
            if (!lease.masked) {
                lease.originalAlpha = item.alpha;
                item.alpha = TabMaskAlpha;
                if (item.alpha != TabMaskAlpha) return NO;
                lease.masked = YES;
            }
        } else {
            TabPlace(item, lease, slots[i]);
        }
    }
    return YES;
}

void ks999_layoutBottomTabs(KS999KwaiCubeBottomBar *bar, NSArray<UIControl *> *items,
                            NSArray<NSDictionary<NSString *, id> *> *rows, NSSet<NSString *> *hidden) {
    if (!NSThread.isMainThread || !bar) return;
    KS999TabLeases *leases = objc_getAssociatedObject(bar, &ks999_tabLeasesKey);
    if (!leases) {
        if (!hidden.count || !items.count) return;
        leases = [NSMapTable weakToStrongObjectsMapTable];
        objc_setAssociatedObject(bar, &ks999_tabLeasesKey, leases, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else if (!leases.count && !hidden.count) return;
    [UIView performWithoutAnimation:^{
        if (!TabApply(bar, items, rows, hidden, leases)) TabReleaseAll(bar, leases);
    }];
}
