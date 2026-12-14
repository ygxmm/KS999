#import "KS999HomeChannelCenter.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>

@interface KS999HomeChannelCenterState : NSObject
@property (nonatomic, weak) UIView *top;
@property (nonatomic, weak) UIScrollView *scroll;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic, assign) CGFloat originX;
@property (nonatomic, assign) CGFloat expectedX;
@property (nonatomic, assign) CGFloat expectedY;
@property (nonatomic, assign) CGSize boundsSize;
@property (nonatomic, assign) CGAffineTransform transform;
@property (nonatomic, assign) BOOL busy;
@end
@implementation KS999HomeChannelCenterState
@end

static NSMapTable<UIView *, KS999HomeChannelCenterState *> *HCCenterStates(void) {
    static NSMapTable<UIView *, KS999HomeChannelCenterState *> *states;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        states = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality
                                       valueOptions:NSPointerFunctionsStrongMemory];
    });
    return states;
}

static BOOL HCObjectGetterValid(id object, SEL selector) {
    if (!object || !selector) return NO;
    Method method = class_getInstanceMethod(object_getClass(object), selector);
    if (!method || method_getNumberOfArguments(method) != 2) return NO;
    char result[32] = {0}, selfType[32] = {0}, commandType[32] = {0};
    method_getReturnType(method, result, sizeof(result));
    method_getArgumentType(method, 0, selfType, sizeof(selfType));
    method_getArgumentType(method, 1, commandType, sizeof(commandType));
    return result[0] == '@' && selfType[0] == '@' && commandType[0] == ':';
}

static id HCObject(id object, NSString *name, BOOL *valid) {
    SEL selector = NSSelectorFromString(name);
    BOOL okay = HCObjectGetterValid(object, selector);
    if (valid) *valid = okay;
    return okay ? ((id (*)(id, SEL))objc_msgSend)(object, selector) : nil;
}

static BOOL HCBoolGetter(id object, NSString *name, BOOL *value) {
    SEL selector = NSSelectorFromString(name);
    Method method = object ? class_getInstanceMethod(object_getClass(object), selector) : NULL;
    if (!method || method_getNumberOfArguments(method) != 2 || sizeof(BOOL) != 1) return NO;
    char result[32] = {0}, selfType[32] = {0}, commandType[32] = {0};
    method_getReturnType(method, result, sizeof(result));
    method_getArgumentType(method, 0, selfType, sizeof(selfType));
    method_getArgumentType(method, 1, commandType, sizeof(commandType));
    if ((result[0] != 'B' && result[0] != 'c') ||
        selfType[0] != '@' || commandType[0] != ':') return NO;
    if (value) *value = ((BOOL (*)(id, SEL))objc_msgSend)(object, selector);
    return YES;
}

static BOOL HCFiniteRect(CGRect rect) {
    return isfinite(rect.origin.x) && isfinite(rect.origin.y) &&
           isfinite(rect.size.width) && isfinite(rect.size.height) &&
           rect.size.width >= 0 && rect.size.height >= 0;
}

static BOOL HCFits(CGRect outer, CGRect inner) {
    const CGFloat e = 0.5;
    return HCFiniteRect(outer) && HCFiniteRect(inner) &&
           CGRectGetMinX(inner) >= CGRectGetMinX(outer) - e &&
           CGRectGetMinY(inner) >= CGRectGetMinY(outer) - e &&
           CGRectGetMaxX(inner) <= CGRectGetMaxX(outer) + e &&
           CGRectGetMaxY(inner) <= CGRectGetMaxY(outer) + e;
}

static BOOL HCOverlaps(CGRect a, CGRect b) {
    CGRect intersection = CGRectIntersection(a, b);
    return !CGRectIsNull(intersection) && intersection.size.width > 0.5 && intersection.size.height > 0.5;
}

static BOOL HCVisible(UIView *view) {
    return view && !view.hidden && isfinite(view.alpha) && view.alpha > 0.01;
}

static BOOL HCCollidesWithButtons(UIView *top, UIScrollView *scroll, UIWindow *window,
                                 NSArray *buttons, CGRect candidate) {
    if (!buttons || ![buttons isKindOfClass:[NSArray class]]) return YES;
    if (buttons.count > 16) return YES;
    for (id value in buttons) {
        if (![value isKindOfClass:[UIView class]]) return YES;
        UIView *button = value;
        if (!HCVisible(button)) continue;
        if (button.window != window || button.superview == scroll) return YES;
        CGRect rect = [top convertRect:button.bounds fromView:button];
        if (!HCFiniteRect(rect)) return YES;
        rect = CGRectIntersection(rect, top.bounds);
        if (!CGRectIsNull(rect) && HCOverlaps(candidate, rect)) return YES;
    }
    return NO;
}

static BOOL HCPlan(UIView *top, UIScrollView *scroll, UIWindow *window, CGFloat *deltaParent) {
    UIView *parent = scroll.superview;
    if (!parent || parent.window != window || !HCVisible(parent) || scroll.window != window ||
        !HCVisible(scroll) || !isfinite(scroll.bounds.size.width) || scroll.bounds.size.width <= 0 ||
        !isfinite(scroll.bounds.size.height) || scroll.bounds.size.height <= 0 ||
        !isfinite(scroll.contentSize.width) || scroll.contentSize.width > scroll.bounds.size.width + 0.5 ||
        !isfinite(scroll.contentOffset.x) || fabs(scroll.contentOffset.x) > 0.5 ||
        (scroll.isScrollEnabled && scroll.alwaysBounceHorizontal)) return NO;

    BOOL itemsValid = NO, leftValid = NO, rightValid = NO, editValid = NO, sortStripValid = NO;
    NSArray *items = HCObject(top, @"viewItems", &itemsValid);
    NSArray *left = HCObject(top, @"leftButtons", &leftValid);
    NSArray *right = HCObject(top, @"rightButtons", &rightValid);
    UIView *edit = HCObject(top, @"editBtn", &editValid);
    BOOL sortInStrip = NO;
    sortStripValid = HCBoolGetter(top, @"editButtonInScrollViewShowed", &sortInStrip);
    if (!itemsValid || !leftValid || !rightValid || !editValid || !sortStripValid ||
        ![items isKindOfClass:[NSArray class]] || items.count == 0 || items.count > 32 ||
        ![left isKindOfClass:[NSArray class]] ||
        ![right isKindOfClass:[NSArray class]] ||
        (edit && ![edit isKindOfClass:[UIView class]])) return NO;

    if (HCVisible(edit)) {
        if (edit.window != window) return NO;
        if (sortInStrip || edit.superview == scroll || [items indexOfObjectIdenticalTo:edit] != NSNotFound) return NO;
    }

    CGRect group = CGRectNull;
    for (id value in items) {
        if (![value isKindOfClass:[UIView class]]) return NO;
        UIView *item = value;
        if (!HCVisible(item)) continue;
        if (item.superview != scroll || item.window != window) return NO;
        CGRect inScroll = [scroll convertRect:item.bounds fromView:item];
        CGRect inTop = [top convertRect:item.bounds fromView:item];
        if (!HCFits(scroll.bounds, inScroll) || !HCFiniteRect(inTop)) return NO;
        group = CGRectIsNull(group) ? inTop : CGRectUnion(group, inTop);
    }
    if (CGRectIsNull(group) || group.size.width <= 0 || !HCFiniteRect(top.bounds)) return NO;

    CGRect scrollRect = [top convertRect:scroll.bounds fromView:scroll];
    CGRect parentRect = [top convertRect:parent.bounds fromView:parent];
    CGFloat shift = CGRectGetMidX(top.bounds) - CGRectGetMidX(group);
    if (!HCFiniteRect(scrollRect) || !HCFiniteRect(parentRect) || !isfinite(shift)) return NO;
    CGRect candidate = CGRectOffset(scrollRect, shift, 0);
    if (!HCFits(top.bounds, candidate) || (parent.clipsToBounds && !HCFits(parentRect, candidate))) return NO;

    CGPoint p0 = [top convertPoint:CGPointZero fromView:parent];
    CGPoint px = [top convertPoint:CGPointMake(1, 0) fromView:parent];
    CGFloat scaleX = px.x - p0.x, crossY = px.y - p0.y;
    if (!isfinite(scaleX) || !isfinite(crossY) || fabs(scaleX) < 0.001 || fabs(crossY) > 0.01) return NO;

    if (HCCollidesWithButtons(top, scroll, window, left, candidate) ||
        HCCollidesWithButtons(top, scroll, window, right, candidate)) return NO;
    if (HCVisible(edit)) {
        CGRect rect = CGRectIntersection([top convertRect:edit.bounds fromView:edit], top.bounds);
        if (!CGRectIsNull(rect) && HCOverlaps(candidate, rect)) return NO;
    }
    if (deltaParent) *deltaParent = shift / scaleX;
    return isfinite(shift / scaleX);
}

static BOOL HCOwns(KS999HomeChannelCenterState *state, UIView *top) {
    UIScrollView *scroll = state.scroll;
    return state.top == top && scroll && state.parent && scroll.superview == state.parent &&
           fabs(scroll.center.x - state.expectedX) <= 0.5 &&
           fabs(scroll.center.y - state.expectedY) <= 0.5 &&
           fabs(scroll.bounds.size.width - state.boundsSize.width) <= 0.5 &&
           fabs(scroll.bounds.size.height - state.boundsSize.height) <= 0.5 &&
           CGAffineTransformEqualToTransform(scroll.transform, state.transform);
}

static void HCSetCenter(UIScrollView *scroll, CGPoint center) {
    if (!scroll) return;
    [UIView performWithoutAnimation:^{ scroll.center = center; }];
}

static void HCReturn(UIView *top, KS999HomeChannelCenterState *state) {
    if (!state) return;
    state.busy = YES;
    UIScrollView *scroll = state.scroll;
    if (HCOwns(state, top)) {
        CGPoint center = scroll.center;
        center.x = state.originX;
        HCSetCenter(scroll, center);
    }
    [HCCenterStates() removeObjectForKey:top];
}

void ks999_syncHomeChannelCenter(UIView *top, BOOL active) {
    if (!top || !NSThread.isMainThread) return;
    NSMapTable<UIView *, KS999HomeChannelCenterState *> *states = HCCenterStates();
    KS999HomeChannelCenterState *state = [states objectForKey:top];
    if (state.busy) return;
    BOOL owned = state && HCOwns(state, top);
    if (state && !owned) {
        [states removeObjectForKey:top];
        state = nil;
    }
    if (!active) {
        HCReturn(top, state);
        return;
    }

    BOOL scrollValid = NO;
    id value = HCObject(top, @"scrollView", &scrollValid);
    if (!scrollValid || ![value isKindOfClass:[UIScrollView class]] || !top.window ||
        !HCVisible(top) || top.window.hidden || top.window.alpha <= 0.01) {
        HCReturn(top, state);
        return;
    }
    UIScrollView *scroll = value;
    if (owned && state.scroll != scroll) {
        HCReturn(top, state);
        state = nil;
        owned = NO;
    }

    CGFloat parentShift = 0;
    if (!HCPlan(top, scroll, top.window, &parentShift)) {
        HCReturn(top, state);
        return;
    }
    if (fabs(parentShift) <= 0.25 && !owned) return;

    CGFloat originX = owned ? state.originX : scroll.center.x;
    if (!state) {
        state = [KS999HomeChannelCenterState new];
        state.top = top;
        state.scroll = scroll;
        state.parent = scroll.superview;
        state.originX = originX;
        [states setObject:state forKey:top];
    }
    state.busy = YES;
    if (fabs(parentShift) > 0.25) {
        CGPoint center = scroll.center;
        center.x += parentShift;
        HCSetCenter(scroll, center);
    }
    if (!owned && fabs(scroll.center.x - originX) <= 0.25) {
        [states removeObjectForKey:top];
        return;
    }
    state.expectedX = scroll.center.x;
    state.expectedY = scroll.center.y;
    state.boundsSize = scroll.bounds.size;
    state.transform = scroll.transform;
    state.busy = NO;
}
