#include "KS999ViewportPolicy.h"
#include <assert.h>
#include <stdio.h>

static unsigned cases;
static bool fits(const KS999ViewportSize s[6], double bar, bool expanded, bool ct, bool ch) {
    return ks999_featuredCommentViewportFits(s[0],s[1],bar,s[2],s[3],s[4],s[5],expanded,ct,ch);
}
#define CHECK(value) do { assert(value); ++cases; } while (0)
static void fixture(KS999ViewportSize s[6], bool expanded) {
    s[0]=(KS999ViewportSize){393,769}; s[1]=(KS999ViewportSize){393,852};
    s[2]=s[3]=s[4]=expanded?s[1]:s[0]; s[5]=s[1];
}
int main(void) {
    KS999ViewportSize s[6];
    // Captured close #18 and #53: config/table/host=769, media=852, bar=83.
    for (unsigned close=0;close<2;close++) {
        fixture(s,false); CHECK(fits(s,83,false,true,true));
        CHECK(!fits(s,83,false,false,true)); CHECK(!fits(s,83,false,true,false));
        // A config setter alone is NOT proof of native reflow.
        s[2]=s[1]; CHECK(!fits(s,83,false,true,true)); CHECK(!fits(s,83,true,true,true));
        s[3]=s[4]=s[1]; CHECK(fits(s,83,true,true,true));
        CHECK(fits(s,83,true,false,false));
        // A second layout observes full height rather than requesting another write.
        CHECK(!fits(s,83,false,true,true));
        s[3]=s[0]; CHECK(!fits(s,83,true,true,true));
    }
    const double bad[]={0,-1,NAN,INFINITY,-INFINITY};
    for (unsigned phase=0;phase<2;phase++) {
        for (unsigned k=0;k<6;k++) for (unsigned dim=0;dim<2;dim++) {
            for (unsigned b=0;b<sizeof(bad)/sizeof(bad[0]);b++) {
                fixture(s,phase); if(dim)s[k].height=bad[b]; else s[k].width=bad[b];
                CHECK(!fits(s,83,phase,true,true));
            }
            fixture(s,phase); if(dim)s[k].height+=.25; else s[k].width+=.25;
            CHECK(!fits(s,83,phase,true,true));
        }
        fixture(s,phase);
        for (unsigned b=0;b<sizeof(bad)/sizeof(bad[0]);b++) CHECK(!fits(s,bad[b],phase,true,true));
        CHECK(!fits(s,2,phase,true,true)); CHECK(!fits(s,82,phase,true,true));
        CHECK(!fits(s,84,phase,true,true)); CHECK(fits(s,83+0.5e-6,phase,true,true));
        CHECK(!fits(s,83+2e-6,phase,true,true));
        s[1].height=770; CHECK(!fits(s,83,phase,true,true));
    }
    printf("featured comment viewport production policy: %u assertions passed\n",cases);
    return 0;
}
