#include "KS999FeaturedAdPolicy.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    unsigned cases=0;
    for (unsigned x=0;x<16;x++) {
        bool native=(x&1)!=0, enabled=(x&2)!=0, known=(x&4)!=0, ad=(x&8)!=0;
        bool result=ks999_featuredFeedAllowed(native,enabled,known,ad);
        assert(result==(native && (!enabled || !known || !ad)));
        if(!native) assert(!result);
        if(!enabled || !known || !ad) assert(result==native);
        cases++;
    }
    // 三张广告与普通视频、直播、未知卡混排；过滤后对象顺序与身份不变。
    const unsigned known[]={1,1,1,1,1,1,0,1,1};
    const unsigned ad[]={0,0,0,1,0,1,0,1,0};
    const unsigned expected[]={0,1,2,4,6,8};
    unsigned n=0;
    for(unsigned i=0;i<9;i++) if(ks999_featuredFeedAllowed(true,true,known[i],ad[i])) assert(expected[n++]==i);
    assert(n==6);
    printf("featured ad policy: %u combinations + mixed nine-card order: pass\n",cases);
}
