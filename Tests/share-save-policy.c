#include "KS999ShareSavePolicy.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    unsigned n = 0;
    for (unsigned flags = 0; flags != 16; ++flags) {
        bool ours = flags & 1, bound = flags & 2, enabled = flags & 4, used = flags & 8;
        for (long long pick = -2; pick <= 3; ++pick) {
            KSShareRoute step = ks999_shareRoute(ours,bound,enabled,used,pick,3);
            bool admit = ours && bound && enabled && !used;
            assert((step == KSSharePass) == !ours);
            assert((step == KSShareSaveOne) == (admit && pick >= 0 && pick < 3));
            assert((step == KSShareSaveAll) == (admit && pick == -1));
            assert((step == KSShareCancel) == (ours && (!admit || pick == -2 || pick == 3)));
            ++n;
        }
    }
    // 只有实际展示的自有模型且尚未提交时才能保存；旧回调不转发。
    assert(ks999_shareRoute(true,true,true,false,0,1) == KSShareSaveOne);
    assert(ks999_shareRoute(true,true,true,true,0,1) == KSShareCancel);
    assert(ks999_shareRoute(true,true,true,false,-1,1) == KSShareCancel);
    assert(ks999_shareRoute(true,true,true,false,0,0) == KSShareCancel);
    assert(ks999_shareIndex(0,0)==-1 && ks999_shareIndex(-1,1)==0);
    assert(ks999_shareIndex(-1,3)==-1 && ks999_shareIndex(3,3)==-1);
    assert(ks999_shareIndex(1,3)==1 && ks999_shareIndex(2,3)==2);
    KS999Quality ranked[] = {
        {2160,3840,6200,1,7000,0,0}, {1920,1080,5500,5,6000,0,0},
        {1080,1920,4200,10,5700,60,2}, {1080,1920,4200,10,5700,30,2},
        {1080,1920,4200,10,5700,30,1}, {1080,1920,4200,1,5700,30,1},
        {720,1280,7000,100,8000,120,3}, {0,0,0,0,0,0,0}
    };
    for (int i=0; i<8; ++i) for (int j=0; j<8; ++j) {
        assert(ks999_compareQuality(ranked[i],ranked[j]) == ((i>j)-(i<j)));
        ++n;
    }
    KS999Quality base = {1080,1920,778,2.05,5700,0,0};
    KS999Quality equal = {1080,1920,778,2.05,5700,0,0};
    KS999Quality lowerPeak = {1080,1920,778,2.05,3400,0,0};
    KS999Quality lowerAvg = {1080,1920,410,2.05,5800,0,0};
    assert(!ks999_compareQuality(base,equal));
    assert(ks999_compareQuality(base,lowerPeak) < 0);
    // 同分辨率同码率：帧率高者优先，帧率相同则 HEVC 优于 H.264。
    KS999Quality fps60 = {1080,1920,4200,10,5700,60,2};
    KS999Quality fps30 = {1080,1920,4200,10,5700,30,2};
    KS999Quality avc = {1080,1920,4200,10,5700,30,1};
    assert(ks999_compareQuality(fps60,fps30) < 0 && ks999_compareQuality(fps30,fps60) > 0);
    assert(ks999_compareQuality(fps30,avc) < 0 && ks999_compareQuality(avc,fps30) > 0);
    assert(!ks999_compareQuality(avc,avc));
    assert(ks999_shouldRetryInvalidPhotoResource(false,true,3302,1,3));
    assert(ks999_shouldRetryInvalidPhotoResource(false,true,3302,2,3));
    assert(!ks999_shouldRetryInvalidPhotoResource(false,true,3302,3,3));
    assert(!ks999_shouldRetryInvalidPhotoResource(false,true,3305,1,3));
    assert(!ks999_shouldRetryInvalidPhotoResource(false,true,3311,1,3));
    assert(!ks999_shouldRetryInvalidPhotoResource(false,false,3302,1,3));
    assert(!ks999_shouldRetryInvalidPhotoResource(true,true,3302,1,3));
    printf("share save: %u combinations plus peak bitrate, gesture and atlas boundaries passed\n", n);
    return 0;
}
