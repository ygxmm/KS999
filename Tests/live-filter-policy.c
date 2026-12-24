#include "KS999LiveFilterPolicy.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    const KS999LiveFilterMode off = KS999LiveFilterOff;
    const KS999LiveFilterMode featured = KS999LiveFilterFeatured;
    const KS999LiveFilterMode all = KS999LiveFilterAll;
    assert(off == 0 && featured == 1 && all == 2);
    const KS999LiveFilterMode options[] = { featured, all };
    const KS999LiveFilterMode initial[] = { off, featured, all };
    const KS999LiveFilterMode disabled[][2] = {{off,off}, {off,featured}, {all,off}};
    const bool applies[][2] = {{false,false}, {false,true}, {true,true}};
    for (int i = 0; i < 3; ++i) {
        for (int j = 0; j < 2; ++j) {
            assert(ks999_liveFilterAfterToggle(initial[i], options[j], true) == options[j]);
            assert(ks999_liveFilterAfterToggle(initial[i], options[j], false) == disabled[i][j]);
            assert(ks999_liveFilterApplies(initial[i], j != 0) == applies[i][j]);
        }
        assert(ks999_liveFilterAfterToggle(initial[i], off, true) == initial[i]);
    }
    KS999LiveFilterMode selected = ks999_liveFilterAfterToggle(featured, all, true);
    selected = ks999_liveFilterAfterToggle(selected, featured, false);
    assert(selected == all);
    selected = ks999_liveFilterAfterToggle(selected, featured, true);
    selected = ks999_liveFilterAfterToggle(selected, all, false);
    assert(selected == featured);
    assert(ks999_liveFilterAfterToggle(selected, featured, false) == off);
    assert(!ks999_liveFilterApplies((KS999LiveFilterMode)3, true));
    assert(!ks999_liveFilterApplies((KS999LiveFilterMode)3, false));
    puts("live filter policy: 12 toggles, 6 scopes, stale and invalid inputs: pass");
    return 0;
}
