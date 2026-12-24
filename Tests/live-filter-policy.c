#include "KS999LiveFilterPolicy.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    const KS999FilterScope off = KS999FilterOff;
    const KS999FilterScope featured = KS999FilterFeatured;
    const KS999FilterScope all = KS999FilterAll;
    assert(off == 0 && featured == 1 && all == 2);
    const KS999FilterScope options[] = { featured, all };
    const KS999FilterScope initial[] = { off, featured, all };
    const KS999FilterScope disabled[][2] = {{off,off}, {off,featured}, {all,off}};
    const bool applies[][2] = {{false,false}, {false,true}, {true,true}};
    for (int i = 0; i < 3; ++i) {
        for (int j = 0; j < 2; ++j) {
            assert(ks999_filterAfterToggle(initial[i], options[j], true) == options[j]);
            assert(ks999_filterAfterToggle(initial[i], options[j], false) == disabled[i][j]);
            assert(ks999_filterApplies(initial[i], j != 0) == applies[i][j]);
        }
        assert(ks999_filterAfterToggle(initial[i], off, true) == initial[i]);
    }
    KS999FilterScope selected = ks999_filterAfterToggle(featured, all, true);
    selected = ks999_filterAfterToggle(selected, featured, false);
    assert(selected == all);
    selected = ks999_filterAfterToggle(selected, featured, true);
    selected = ks999_filterAfterToggle(selected, all, false);
    assert(selected == featured);
    assert(ks999_filterAfterToggle(selected, featured, false) == off);
    assert(!ks999_filterApplies((KS999FilterScope)3, true));
    assert(!ks999_filterApplies((KS999FilterScope)3, false));
    puts("live filter policy: 12 toggles, 6 scopes, stale and invalid inputs: pass");
    return 0;
}
