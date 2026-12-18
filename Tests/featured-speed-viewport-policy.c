#include "KS999ViewportPolicy.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>

static unsigned cases;
#define CHECK(value) do { assert(value); ++cases; } while (0)

static KS999FeaturedSpeedViewportFacts fixture(void) {
    KS999FeaturedSpeedViewportFacts f = {0};
    f.enabled = true;
    f.barHidden = true;
    f.longPressSpeed = true;
    f.speedGetterAvailable = true;
    f.hasLease = true;
    f.sameBar = true;
    f.sameOwner = true;
    f.sameTable = true;
    f.sameConfig = true;
    f.tableAssociation = true;
    f.tableUntransformed = true;
    f.selectedOwner = true;
    f.sameWindow = true;
    f.sameParents = true;
    f.sameItem = true;
    f.sameModel = true;
    f.sameFeed = true;
    f.sameCell = true;
    f.sameDetail = true;
    f.sameHost = true;
    f.sameIndex = true;
    f.sameBarHeight = true;
    f.ordinaryDetail = true;
    f.video = true;
    f.notImage = true;
    f.notAd = true;
    f.nativeSize = (KS999ViewportSize){393, 769};
    f.fullSize = (KS999ViewportSize){393, 852};
    f.configuredSize = f.fullSize;
    f.tableSize = f.fullSize;
    f.hostSize = f.fullSize;
    f.barHeight = 83;
    return f;
}

int main(void) {
    KS999FeaturedSpeedViewportFacts f = fixture();
    // Existing full lease + same card + ABI-verified long press + hidden bar.
    CHECK(ks999_featuredSpeedViewportLeaseEligible(f));

    // A visible ordinary callback may establish the weak anchor, but does not
    // authorize a hidden callback unless the getter subsequently becomes true.
    f.barHidden = false;
    f.longPressSpeed = false;
    CHECK(ks999_featuredSpeedViewportLeaseEligible(f));
    f.barHidden = true;
    f.longPressSpeed = false;
    CHECK(!ks999_featuredSpeedViewportLeaseEligible(f));
    f.longPressSpeed = true;
    CHECK(ks999_featuredSpeedViewportLeaseEligible(f));

    // Recorded 10129 state: long-press speed also sets clean-screen=true.
    // Pure clean-screen never permits a visible anchor or hidden hold.
    f = fixture(); f.cleanScreenMode = true;
    CHECK(ks999_featuredSpeedViewportLeaseEligible(f));
    f.longPressSpeed = false;
    CHECK(!ks999_featuredSpeedViewportLeaseEligible(f));
    f.barHidden = false;
    CHECK(!ks999_featuredSpeedViewportLeaseEligible(f));
    f = fixture(); f.barHidden = false; f.longPressSpeed = false;
    CHECK(ks999_featuredSpeedViewportLeaseEligible(f));

#define REJECT(field) do { f = fixture(); f.field = false; CHECK(!ks999_featuredSpeedViewportLeaseEligible(f)); } while (0)
    REJECT(hasLease);
    f = fixture(); f.restored = true; CHECK(!ks999_featuredSpeedViewportLeaseEligible(f));
    REJECT(enabled);
    REJECT(speedGetterAvailable);
    REJECT(sameBar);
    REJECT(sameOwner);
    REJECT(sameTable);
    REJECT(sameConfig);
    REJECT(tableAssociation);
    REJECT(tableUntransformed);
    REJECT(selectedOwner);
    REJECT(sameWindow);
    REJECT(sameParents);
    REJECT(sameItem);
    REJECT(sameModel);
    REJECT(sameFeed);
    REJECT(sameCell);
    REJECT(sameDetail);
    REJECT(sameHost);
    REJECT(sameIndex);
    REJECT(sameBarHeight);
    REJECT(ordinaryDetail);
    REJECT(video);
    REJECT(notImage);
    REJECT(notAd);
#undef REJECT

    f = fixture(); f.configuredSize.height = 769; CHECK(!ks999_featuredSpeedViewportLeaseEligible(f));
    f = fixture(); f.tableSize.height = 769; CHECK(!ks999_featuredSpeedViewportLeaseEligible(f));
    f = fixture(); f.hostSize.height = 853; CHECK(!ks999_featuredSpeedViewportLeaseEligible(f));
    f = fixture(); f.fullSize.height = 853; CHECK(!ks999_featuredSpeedViewportLeaseEligible(f));
    f = fixture(); f.barHeight = 82; CHECK(!ks999_featuredSpeedViewportLeaseEligible(f));
    f = fixture(); f.nativeSize.width = 392; CHECK(!ks999_featuredSpeedViewportLeaseEligible(f));
    f = fixture(); f.fullSize.width = 394; CHECK(!ks999_featuredSpeedViewportLeaseEligible(f));
    f = fixture(); f.hostSize.height = NAN; CHECK(!ks999_featuredSpeedViewportLeaseEligible(f));
    f = fixture(); f.barHeight = INFINITY; CHECK(!ks999_featuredSpeedViewportLeaseEligible(f));

    printf("featured speed viewport production policy: %u assertions passed\n", cases);
    return 0;
}
