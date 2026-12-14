#import <UIKit/UIKit.h>

// Read one top bar's current editBtn, viewItems, leftButtons and rightButtons
// through the caller's checked getters. nil rejects an ambiguous role; an empty
// array is valid. No native array or button is modified here.
static inline NSArray *ks999_homeChannelProtectedRight(UIView *top, id edit,
                                                        id items, id left, id right) {
    if (!top || ![items isKindOfClass:NSArray.class] || [items count] > 32 ||
        ![left isKindOfClass:NSArray.class] || [left count] > 8 ||
        ![right isKindOfClass:NSArray.class] || [right count] > 8) return nil;
    if (!edit) return right;
    for (id value in items) if (value == edit) return nil;
    for (id value in left) if (value == edit) return nil;
    NSUInteger slot = [right indexOfObjectIdenticalTo:edit];
    if (slot == NSNotFound) return right; // Native scrolling-strip placement.

    // Kuaishou 14.11.10 moves the very same editBtn beside search when the
    // strip shrinks. Menu also uses the navigation class: identity is required.
    Class navigation = NSClassFromString(@"KSCubeTopBarNavigationButton");
    Class searchClass = NSClassFromString(@"KSSearchEntryBaseButton");
    if (!navigation || !searchClass || ![edit isKindOfClass:UIView.class] ||
        ![edit isKindOfClass:navigation] || [edit isKindOfClass:searchClass] ||
        ![(UIView *)edit isDescendantOfView:top]) return nil;
    NSUInteger searchCount = 0;
    for (NSUInteger i = 0; i < [right count]; ++i) {
        id peer = [right objectAtIndex:i];
        if (i == slot) continue;
        if (peer == edit || ![peer isKindOfClass:UIView.class] ||
            ![(UIView *)peer isDescendantOfView:top]) return nil;
        if ([peer isKindOfClass:searchClass]) ++searchCount;
    }
    if (searchCount != 1) return nil;
    // Only the edit control changes placement. Runtime compares all other
    // roles in order, including search geometry, against the original snapshot.
    NSMutableArray *peers = [right mutableCopy];
    [peers removeObjectAtIndex:slot];
    return [peers copy];
}
