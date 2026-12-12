#import "KS999PublishTime.h"
#import "KS999Config.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <substrate.h>
#import <math.h>
#import <string.h>

// Revocable, main-thread-only enhancement. The native elements input owns layout;
// items is an output and is never written. No model binding or geometry writes.
static char ks999_ptStateKey, ks999_ptOwnedKey, ks999_ptBudgetKey;
static NSHashTable<UIView *> *ks999_ptGroups;
static NSUInteger ks999_ptBusy, ks999_ptDepth;
static id ks999_ptObserver;
static Class ks999_ptGroupClass, ks999_ptCellClass, ks999_ptElementClass;

@interface KS999PTBinding : NSObject
@property (nonatomic, weak) UIView *parent;
@property (nonatomic, weak) UIView *cell;
@property (nonatomic, weak) id item;
@property (nonatomic, weak) id feed;
@property (nonatomic) double milliseconds;
@end
@implementation KS999PTBinding
@end
@interface KS999PTHidden : NSObject
@property (nonatomic, weak) UIView *view;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic, weak) UILabel *anchor;
@property (nonatomic, weak) UIView *anchorParent;
@property (nonatomic) BOOL requiresAnchor;
@property (nonatomic, copy) NSString *text;
@end
@implementation KS999PTHidden
@end
@interface KS999PTState : NSObject
@property (nonatomic, strong) KS999PTBinding *binding;
@property (nonatomic, copy) NSArray *original;
@property (nonatomic, copy) NSArray *installed;
@property (nonatomic, strong) id row;
@property (nonatomic, weak) id author;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, strong) NSMutableArray<KS999PTHidden *> *hidden;
@end
@implementation KS999PTState
@end
@interface KS999PTBudget : NSObject
@property (nonatomic) NSTimeInterval start;
@property (nonatomic) NSUInteger count;
@end
@implementation KS999PTBudget
@end

static BOOL ks999_ptABI(Class cls, SEL sel, const char *encoding, BOOL classMethod) {
    Method m = cls ? (classMethod ? class_getClassMethod(cls, sel) : class_getInstanceMethod(cls, sel)) : NULL;
    const char *actual = m ? method_getTypeEncoding(m) : NULL;
    return actual && strcmp(actual, encoding) == 0;
}
static BOOL ks999_ptHas(id object, SEL sel, const char *encoding) {
    return object && ks999_ptABI(object_getClass(object), sel, encoding, NO);
}
static id ks999_ptGet(id object, SEL sel) {
    if (!ks999_ptHas(object, sel, "@16@0:8")) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, sel);
}
static UIView *ks999_ptView(id element) {
    id view = ks999_ptGet(element, NSSelectorFromString(@"elementView"));
    return [view isKindOfClass:UIView.class] ? view : nil;
}
static UILabel *ks999_ptLabel(id element) {
    id label = ks999_ptGet(element, NSSelectorFromString(@"descLabel"));
    return [label isKindOfClass:UILabel.class] ? label : nil;
}
static NSArray *ks999_ptElements(UIView *group) {
    id value = ks999_ptGet(group, NSSelectorFromString(@"elements"));
    return [value isKindOfClass:NSArray.class] ? value : nil;
}
static BOOL ks999_ptOrder(NSArray *a, NSArray *b) {
    if (!a || !b || a.count != b.count) return NO;
    for (NSUInteger i = 0; i < a.count; ++i) if (a[i] != b[i]) return NO;
    return YES;
}
static BOOL ks999_ptOwned(id element) {
    // Object-local provenance, not an accumulating raw-address tombstone set.
    return [objc_getAssociatedObject(element, &ks999_ptOwnedKey) boolValue];
}
static NSArray *ks999_ptWithoutOwned(NSArray *values) {
    if (![values isKindOfClass:NSArray.class]) return values;
    NSMutableArray *clean = nil;
    for (NSUInteger i = 0; i < values.count; ++i) {
        if (ks999_ptOwned(values[i])) {
            if (!clean) clean = [[values subarrayWithRange:NSMakeRange(0, i)] mutableCopy];
        } else if (clean) [clean addObject:values[i]];
    }
    return clean ? [clean copy] : values;
}
static KS999PTBinding *ks999_ptBinding(UIView *group) {
    if (!NSThread.isMainThread || !group.superview) return nil;
    UIView *cell = group;
    NSUInteger depth = 0;
    while (cell && ![cell isKindOfClass:ks999_ptCellClass] && depth++ < 18) cell = cell.superview;
    if (!cell || ![cell isKindOfClass:ks999_ptCellClass]) return nil;
    id item = ks999_ptGet(cell, NSSelectorFromString(@"grootViewItem"));
    id feed = ks999_ptGet(item, NSSelectorFromString(@"itemFeedInfo"));
    // Observed timestamp ABI is OBJECT (@16@0:8), returning NSNumber milliseconds.
    id timestamp = ks999_ptGet(feed, NSSelectorFromString(@"timestamp"));
    if (!item || !feed || ![timestamp isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)timestamp) == CFBooleanGetTypeID()) return nil;
    double ms = [timestamp doubleValue];
    if (!isfinite(ms)) return nil;
    KS999PTBinding *b = [KS999PTBinding new];
    b.parent = group.superview; b.cell = cell; b.item = item; b.feed = feed; b.milliseconds = ms;
    return b;
}
static BOOL ks999_ptSame(KS999PTBinding *a, KS999PTBinding *b) {
    return a && b && a.parent && a.cell && a.item && a.feed &&
        a.parent == b.parent && a.cell == b.cell && a.item == b.item && a.feed == b.feed &&
        a.milliseconds == b.milliseconds;
}
static NSString *ks999_ptText(double milliseconds) {
    // feed.timestamp is the frozen source, not server-verified publication semantics.
    // Never substitute wall-clock time. "now" only rejects implausible source values.
    double now = NSDate.date.timeIntervalSince1970 * 1000.0;
    if (!isfinite(milliseconds) || milliseconds < 946684800000.0 || milliseconds > now + 86400000.0) return nil;
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    formatter.timeZone = NSTimeZone.localTimeZone;
    formatter.dateFormat = @"yyyy.MM.dd HH:mm";
    return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:milliseconds / 1000.0]];
}
static BOOL ks999_ptRelative(NSString *text) {
    if (![text isKindOfClass:NSString.class] || text.length > 64) return NO;
    static NSRegularExpression *pattern;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Full known native time/date formats only, never date-like prefixes.
        // This matcher is consumed exclusively by native time/author elements.
        pattern = [NSRegularExpression regularExpressionWithPattern:
            @"^(?:[0-9]+\\s*(?:秒|分钟|小时|天|周|个月|月|年)前|刚刚|(?:今天|昨天|前天)(?:\\s+[0-9]{1,2}:[0-9]{2})?|(?:[12][0-9]{3}([./-])(?:0?[1-9]|1[0-2])\\1(?:0?[1-9]|[12][0-9]|3[01])|[12][0-9]{3}年(?:0?[1-9]|1[0-2])月(?:0?[1-9]|[12][0-9]|3[01])日|(?:0?[1-9]|1[0-2])([-./])(?:0?[1-9]|[12][0-9]|3[01])|(?:0?[1-9]|1[0-2])月(?:0?[1-9]|[12][0-9]|3[01])日)(?:\\s+(?:[01]?[0-9]|2[0-3]):[0-5][0-9])?)$"
            options:0 error:NULL];
    });
    return [pattern numberOfMatchesInString:text options:0 range:NSMakeRange(0, text.length)] == 1;
}
static void ks999_ptRestoreHidden(KS999PTState *state, BOOL same) {
    if (same) for (KS999PTHidden *lease in state.hidden) {
        UIView *v = lease.view; UILabel *anchor = lease.anchor;
        // A split lease is independently owned: its old label may be detached
        // and released while the split remains mounted. Label leases still need
        // their original physical anchor and parent; neither permits rebind replay.
        BOOL anchorOK = !lease.requiresAnchor ||
            (anchor && lease.anchorParent && anchor.superview == lease.anchorParent);
        if (v && lease.parent && v.superview == lease.parent && anchorOK && v.hidden) v.hidden = NO;
    }
    [state.hidden removeAllObjects];
}
static void ks999_ptSuppress(KS999PTState *state) {
    // Return our physical leases BEFORE testing current text/getter identity:
    // a new date, non-time text, or replacement descLabel must not strand hides.
    ks999_ptRestoreHidden(state, YES);
    UILabel *label = ks999_ptLabel(state.author);
    if (!label || !ks999_ptRelative(label.text)) return;
    id split = ks999_ptGet(state.author, NSSelectorFromString(@"splitPointView"));
    NSArray *views = [split isKindOfClass:UIView.class] ? @[label, split] : @[label];
    for (UIView *view in views) {
        if (!view.superview) continue;
        KS999PTHidden *existing = nil;
        for (KS999PTHidden *lease in state.hidden) if (lease.view == view) existing = lease;
        if (!existing && !view.hidden) {
            existing = [KS999PTHidden new]; existing.view = view; existing.parent = view.superview;
            existing.requiresAnchor = (view == label);
            existing.anchor = existing.requiresAnchor ? label : nil;
            existing.anchorParent = existing.requiresAnchor ? label.superview : nil;
            existing.text = label.text; [state.hidden addObject:existing];
        }
        if (existing && view.superview == existing.parent && [label.text isEqualToString:existing.text]) view.hidden = YES;
    }
}
static void ks999_ptWrite(UIView *group, NSArray *elements) {
    SEL set = NSSelectorFromString(@"setElements:"), reload = NSSelectorFromString(@"reloadData");
    if (!ks999_ptHas(group, set, "v24@0:8@16") || !ks999_ptHas(group, reload, "v16@0:8")) return;
    ++ks999_ptBusy;
    @try {
        ((void (*)(id, SEL, id))objc_msgSend)(group, set, elements);
        // Native reentrancy can replace input; do not reload a superseded transaction.
        if (ks999_ptOrder(ks999_ptElements(group), elements))
            ((void (*)(id, SEL))objc_msgSend)(group, reload);
    } @finally { --ks999_ptBusy; }
}
static void ks999_ptRetire(UIView *group, BOOL restoreInput, BOOL filterInput) {
    KS999PTState *state = objc_getAssociatedObject(group, &ks999_ptStateKey);
    if (!state) return;
    BOOL same = ks999_ptSame(state.binding, ks999_ptBinding(group));
    NSArray *current = ks999_ptElements(group);
    // Unpublish before reentering any native method. No old native replay across binding.
    objc_setAssociatedObject(group, &ks999_ptStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [ks999_ptGroups removeObject:group];
    ks999_ptRestoreHidden(state, same);
    if (restoreInput && same && ks999_ptOrder(current, state.installed)) {
        ks999_ptWrite(group, state.original);
    } else if (filterInput) {
        NSArray *clean = ks999_ptWithoutOwned(current);
        if (clean != current) ks999_ptWrite(group, clean);
    }
    UIView *view = ks999_ptView(state.row);
    if (view && view.superview == group) [view removeFromSuperview];
}

static BOOL ks999_ptAdmit(UIView *group) {
    // One-second per-group budget, not a process-lifetime creation cap.
    // A pathological native rebuild yields until a later real lifecycle event;
    // no timer, polling, or queued stale binding is used to resume writes.
    KS999PTBudget *budget = objc_getAssociatedObject(group, &ks999_ptBudgetKey);
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (!budget) {
        budget = [KS999PTBudget new]; budget.start = now;
        objc_setAssociatedObject(group, &ks999_ptBudgetKey, budget, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (now - budget.start >= 1.0) { budget.start = now; budget.count = 0; }
    if (budget.count >= 8) return NO;
    ++budget.count; return YES;
}
static id ks999_ptNewRow(NSString *text) {
    if (!ks999_ptABI(ks999_ptElementClass, @selector(alloc), "@16@0:8", YES) ||
        !ks999_ptABI(ks999_ptElementClass, @selector(init), "@16@0:8", NO)) return nil;
    // NSObject alloc/init retain conventions stay visible to ARC; private calls
    // below use guarded objc_msgSend and require no private app declaration.
    id row = [[ks999_ptElementClass alloc] init];
    SEL setup = NSSelectorFromString(@"setupUIViews");
    if (!ks999_ptHas(row, setup, "v16@0:8")) return nil;
    ((void (*)(id, SEL))objc_msgSend)(row, setup);
    UILabel *label = ks999_ptLabel(row); UIView *view = ks999_ptView(row);
    id icon = ks999_ptGet(row, NSSelectorFromString(@"iconImageView"));
    UIColor *color = ks999_publishTimeColor();
    if (!label || !view || (icon && ![icon isKindOfClass:UIView.class]) || ![color isKindOfClass:UIColor.class]) return nil;
    label.text = text; label.textColor = color;
    label.font = [UIFont systemFontOfSize:13.0]; label.numberOfLines = 1;
    label.adjustsFontSizeToFitWidth = YES; label.minimumScaleFactor = .65;
    if (icon) ((UIView *)icon).hidden = YES;
    view.userInteractionEnabled = NO;
    objc_setAssociatedObject(row, &ks999_ptOwnedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return row;
}
static void ks999_ptApply(UIView *group) {
    if (!NSThread.isMainThread || ks999_ptBusy || ks999_ptDepth || ![group isKindOfClass:ks999_ptGroupClass]) return;
    KS999PTState *old = objc_getAssociatedObject(group, &ks999_ptStateKey);
    // Cold default-off path performs no view writes and no reload.
    if (!ks999_isPublishTimeEnabled()) { if (old) ks999_ptRetire(group, YES, YES); return; }
    ++ks999_ptBusy;
    @try {
        KS999PTBinding *binding = ks999_ptBinding(group);
        NSString *text = binding ? ks999_ptText(binding.milliseconds) : nil;
        NSArray *input = ks999_ptElements(group);
        if (old && binding && text && ks999_ptSame(old.binding, binding) &&
            ks999_ptOrder(input, old.installed) && [text isEqualToString:old.text]) {
            UIColor *color = ks999_publishTimeColor();
            if ([color isKindOfClass:UIColor.class]) ks999_ptLabel(old.row).textColor = color;
            ks999_ptSuppress(old); return;
        }
        if (old) ks999_ptRetire(group, YES, YES);
        if (!binding || !text || !ks999_ptSame(binding, ks999_ptBinding(group))) return;
        input = ks999_ptElements(group);
        if (!input || input.count == 0 || input.count >= 40) return;
        id caption = nil, author = nil;
        Class captionClass = objc_lookUpClass("KSSlideCaptionItemElement");
        Class authorClass = objc_lookUpClass("KSSlideAuthorTagElement");
        NSUInteger captionCount = 0, authorCount = 0;
        for (id element in input) {
            if (ks999_ptOwned(element)) return;
            if (captionClass && [element isKindOfClass:captionClass]) { caption = element; ++captionCount; }
            if (authorClass && [element isKindOfClass:authorClass]) { author = element; ++authorCount; }
        }
        if (captionCount != 1 || authorCount > 1) return;
        // Missing author/time is legitimate; a missing caption view is not yet
        // eligible. Never dereference a null private elementView/superview.
        UIView *captionView = ks999_ptView(caption);
        UIView *authorView = author ? ks999_ptView(author) : nil;
        if (!captionView || captionView.superview != group ||
            (author && (!authorView || authorView.superview != group)) ||
            (author && [input indexOfObjectIdenticalTo:author] > [input indexOfObjectIdenticalTo:caption])) return;
        if (!ks999_ptAdmit(group)) return;
        id row = ks999_ptNewRow(text);
        if (!row || !ks999_ptSame(binding, ks999_ptBinding(group)) ||
            !ks999_ptOrder(input, ks999_ptElements(group))) return;
        NSMutableArray *planned = [NSMutableArray arrayWithCapacity:input.count + 1];
        for (id element in input) {
            // Suppress only native relative-time rows, never an unrelated element.
            BOOL nativeRelative = [element isKindOfClass:ks999_ptElementClass] &&
                ks999_ptRelative(ks999_ptLabel(element).text);
            if (!nativeRelative) [planned addObject:element];
            if (element == caption) [planned addObject:row];
        }
        KS999PTState *state = [KS999PTState new];
        state.binding = binding; state.original = input; state.installed = planned;
        state.row = row; state.author = author; state.text = text; state.hidden = [NSMutableArray array];
        objc_setAssociatedObject(group, &ks999_ptStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [ks999_ptGroups addObject:group];
        // First native input transaction; only after successful commit acquire
        // author visibility. Native reflow is the sole geometry writer.
        ks999_ptWrite(group, state.installed);
        if (ks999_ptSame(binding, ks999_ptBinding(group)) && ks999_ptOrder(ks999_ptElements(group), state.installed))
            ks999_ptSuppress(state);
        else ks999_ptRetire(group, NO, YES);
    } @catch (__unused NSException *exception) {
        // Fail closed for this optional feature; cleanup cannot replay old input.
        @try { ks999_ptRetire(group, YES, YES); } @catch (__unused NSException *cleanupException) {}
    } @finally { --ks999_ptBusy; }
}
static void ks999_ptScan(UIView *root) {
    if (!root || !NSThread.isMainThread || ks999_ptBusy || ks999_ptDepth || !ks999_isPublishTimeEnabled()) return;
    NSMutableArray<UIView *> *stack = [NSMutableArray arrayWithObject:root];
    NSMutableArray<NSNumber *> *depths = [NSMutableArray arrayWithObject:@0];
    NSHashTable<UIView *> *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSUInteger visits = 0;
    while (stack.count && visits++ < 900) {
        UIView *view = stack.lastObject; NSUInteger depth = depths.lastObject.unsignedIntegerValue;
        [stack removeLastObject]; [depths removeLastObject];
        if ([seen containsObject:view]) continue;
        [seen addObject:view];
        if ([view isKindOfClass:ks999_ptGroupClass]) ks999_ptApply(view);
        // Linear groups may contain other groups. Unqualified outer groups must
        // not prune a nested caption/metadata group from lifecycle discovery.
        if (depth >= 22) continue;
        NSArray *children = view.subviews;
        NSUInteger count = MIN(children.count, (NSUInteger)40);
        for (NSUInteger i = 0; i < count && stack.count < 900; ++i) {
            [stack addObject:children[i]]; [depths addObject:@(depth + 1)];
        }
    }
}
static void ks999_ptCleanCell(UIView *cell) {
    for (UIView *group in ks999_ptGroups.allObjects) {
        KS999PTState *state = objc_getAssociatedObject(group, &ks999_ptStateKey);
        if (state.binding.cell == cell) ks999_ptRetire(group, YES, YES);
    }
}

// Five proved native entrypoints; each typed original is called exactly once.
static void (*ks999_ptOrigSetElements)(id, SEL, id);
static void (*ks999_ptOrigSetItem)(id, SEL, id);
static void (*ks999_ptOrigWillOn)(id, SEL);
static void (*ks999_ptOrigDidOn)(id, SEL);
static void (*ks999_ptOrigDidOut)(id, SEL);
static BOOL ks999_ptEnter(void) {
    if (!NSThread.isMainThread || ks999_ptBusy || ks999_ptDepth >= 8) return NO;
    ++ks999_ptDepth; return YES;
}
static void ks999_ptSetElements(id receiver, SEL selector, id input) {
    BOOL entered = ks999_ptEnter();
    id forwarded = input;
    if (entered) @try {
        KS999PTState *state = objc_getAssociatedObject(receiver, &ks999_ptStateKey);
        BOOL installed = state && ks999_ptSame(state.binding, ks999_ptBinding(receiver)) &&
            ks999_ptOrder(input, state.installed);
        if (!installed) {
            // External input wins: never replay the previous native array here.
            if ([input isKindOfClass:NSArray.class]) forwarded = ks999_ptWithoutOwned(input);
            if (state) ks999_ptRetire(receiver, NO, NO);
        }
    } @catch (__unused NSException *exception) { /* preserve original call */ }
    @try { ks999_ptOrigSetElements(receiver, selector, forwarded); }
    @finally { if (entered) --ks999_ptDepth; }
    if (entered && !ks999_ptDepth) ks999_ptApply(receiver);
}
static void ks999_ptSetItem(id receiver, SEL selector, id item) {
    BOOL entered = ks999_ptEnter();
    if (entered) @try { ks999_ptCleanCell(receiver); } @catch (__unused NSException *exception) {}
    @try { ks999_ptOrigSetItem(receiver, selector, item); }
    @finally { if (entered) --ks999_ptDepth; }
    if (entered && !ks999_ptDepth) ks999_ptScan(receiver);
}
static void ks999_ptWillOn(id receiver, SEL selector) {
    // Proven early lifecycle prepares native elements before its layout pass.
    if (NSThread.isMainThread && !ks999_ptBusy && !ks999_ptDepth)
        @try { ks999_ptScan(receiver); } @catch (__unused NSException *exception) {}
    BOOL entered = ks999_ptEnter();
    @try { ks999_ptOrigWillOn(receiver, selector); }
    @finally { if (entered) --ks999_ptDepth; }
    if (entered && !ks999_ptDepth) ks999_ptScan(receiver);
}
static void ks999_ptDidOn(id receiver, SEL selector) {
    BOOL entered = ks999_ptEnter();
    @try { ks999_ptOrigDidOn(receiver, selector); }
    @finally { if (entered) --ks999_ptDepth; }
    if (entered && !ks999_ptDepth) ks999_ptScan(receiver);
}
static void ks999_ptDidOut(id receiver, SEL selector) {
    BOOL entered = ks999_ptEnter();
    if (entered) @try { ks999_ptCleanCell(receiver); } @catch (__unused NSException *exception) {}
    @try { ks999_ptOrigDidOut(receiver, selector); }
    @finally { if (entered) --ks999_ptDepth; }
    // No post-out reapplication.
}
static void ks999_ptRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ ks999_ptRefresh(); }); return;
    }
    // No captured model/group in queued work: all bindings are resolved at execution.
    for (UIView *group in ks999_ptGroups.allObjects) ks999_ptApply(group);
    if (ks999_isPublishTimeEnabled()) {
        NSUInteger count = 0, sceneCount = 0;
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (++sceneCount > 16) break;
            if (![scene isKindOfClass:UIWindowScene.class] ||
                (scene.activationState != UISceneActivationStateForegroundActive &&
                 scene.activationState != UISceneActivationStateForegroundInactive)) continue;
            // Discover within a relevant scene; UIApplication.windows is deprecated.
            for (UIWindow *window in ((UIWindowScene *)scene).windows) {
                if (++count > 16) return;
                if (window.isKeyWindow && !window.hidden) ks999_ptScan(window);
            }
        }
    }
}
BOOL ks999_installPublishTimeHooks(void) {
    static BOOL installed;
    if (!NSThread.isMainThread) return NO; // parent owns one main-thread installation
    if (installed) return YES;
    Class group = objc_lookUpClass("KSSlideLinearGroupView");
    Class cell = objc_lookUpClass("KSTBrowseTableViewCell");
    Class element = objc_lookUpClass("KSSlidePublishTimeElement");
    SEL set = NSSelectorFromString(@"setElements:"), bind = NSSelectorFromString(@"setGrootViewItem:");
    SEL will = NSSelectorFromString(@"changeStateToWillOnTableView");
    SEL did = NSSelectorFromString(@"changeStateToDidOnTableView");
    SEL out = NSSelectorFromString(@"changeStateToDidOutTableView");
    if (!group || !cell || !element || !objc_lookUpClass("KSSlideCaptionItemElement") ||
        !ks999_ptABI(group, set, "v24@0:8@16", NO) ||
        !ks999_ptABI(group, NSSelectorFromString(@"reloadData"), "v16@0:8", NO) ||
        !ks999_ptABI(group, NSSelectorFromString(@"elements"), "@16@0:8", NO) ||
        !ks999_ptABI(cell, bind, "v24@0:8@16", NO) ||
        !ks999_ptABI(cell, will, "v16@0:8", NO) ||
        !ks999_ptABI(cell, did, "v16@0:8", NO) ||
        !ks999_ptABI(cell, out, "v16@0:8", NO) ||
        !ks999_ptABI(cell, NSSelectorFromString(@"grootViewItem"), "@16@0:8", NO) ||
        !ks999_ptABI(element, @selector(alloc), "@16@0:8", YES) ||
        !ks999_ptABI(element, @selector(init), "@16@0:8", NO) ||
        !ks999_ptABI(element, NSSelectorFromString(@"setupUIViews"), "v16@0:8", NO) ||
        !ks999_ptABI(element, NSSelectorFromString(@"descLabel"), "@16@0:8", NO) ||
        !ks999_ptABI(element, NSSelectorFromString(@"iconImageView"), "@16@0:8", NO) ||
        !ks999_ptABI(element, NSSelectorFromString(@"elementView"), "@16@0:8", NO)) return NO;
    ks999_ptGroupClass = group; ks999_ptCellClass = cell; ks999_ptElementClass = element;
    ks999_ptGroups = [NSHashTable weakObjectsHashTable];
    MSHookMessageEx(group, set, (IMP)ks999_ptSetElements, (IMP *)&ks999_ptOrigSetElements);
    MSHookMessageEx(cell, bind, (IMP)ks999_ptSetItem, (IMP *)&ks999_ptOrigSetItem);
    MSHookMessageEx(cell, will, (IMP)ks999_ptWillOn, (IMP *)&ks999_ptOrigWillOn);
    MSHookMessageEx(cell, did, (IMP)ks999_ptDidOn, (IMP *)&ks999_ptOrigDidOn);
    MSHookMessageEx(cell, out, (IMP)ks999_ptDidOut, (IMP *)&ks999_ptOrigDidOut);
    installed = YES;
    ks999_ptObserver = [NSNotificationCenter.defaultCenter
        addObserverForName:KS999PublishTimePreferencesDidChangeNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) { ks999_ptRefresh(); }];
    if (ks999_isPublishTimeEnabled()) ks999_ptRefresh();
    return YES;
}
