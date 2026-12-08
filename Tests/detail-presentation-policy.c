#include "KS999DetailPresentationPolicy.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    unsigned n=0;
    for (unsigned mask=0;mask<32;mask++) {
        bool owned=mask&1,idle=mask&2,hide=mask&4,clear=mask&8,exclusive=mask&16;
        KS999DetailBarMode expected=KS999DetailBarNative;
        if (owned && idle) {
            if (hide && exclusive) expected=KS999DetailBarHidden;
            else if (clear) expected=KS999DetailBarTransparent;
        }
        assert(ks999_detailBarMode(owned,idle,hide,clear,exclusive)==expected);n++;
    }
    // 同一栏反复关开，两设置的所有组合；旁边按钮只随整栏显隐，不走透明替身。
    bool hide=false,clear=false;
    assert(ks999_detailBarMode(true,true,hide,clear,true)==KS999DetailBarNative);n++;
    hide=true;assert(ks999_detailBarMode(true,true,hide,clear,true)==KS999DetailBarHidden);n++;
    clear=true;assert(ks999_detailBarMode(true,true,hide,clear,true)==KS999DetailBarHidden);n++;
    hide=false;assert(ks999_detailBarMode(true,true,hide,clear,true)==KS999DetailBarTransparent);n++;
    assert(ks999_detailBarMode(true,false,hide,clear,true)==KS999DetailBarNative);n++;
    assert(ks999_detailBarMode(false,true,true,clear,true)==KS999DetailBarNative);n++;
    clear=false;assert(ks999_detailBarMode(true,true,hide,clear,true)==KS999DetailBarNative);n++;
    // 底层评论背景仍归当前组件、父链和自身值未变时，输入子树替换不得漏掉背景恢复。
    KS999DetailBarRestoreFacts r={true,true,true,true,true,false,true};
    assert(ks999_detailCanRestoreBarProperty(r));n++;
    // 内层控件只有当前输入绑定仍一致时才恢复。
    r.isOuterBackground=false;r.sameInputBinding=true;assert(ks999_detailCanRestoreBarProperty(r));n++;
    r.sameInputBinding=false;assert(!ks999_detailCanRestoreBarProperty(r));n++;
    r.isOuterBackground=true;assert(ks999_detailCanRestoreBarProperty(r));n++;
    // 当前接收者换成新组件/外层背景/父链/窗口或属性已被外部改写，一律不覆盖。
    r.sameComponent=false;assert(!ks999_detailCanRestoreBarProperty(r));n++;r.sameComponent=true;
    r.sameParent=false;assert(!ks999_detailCanRestoreBarProperty(r));n++;r.sameParent=true;
    r.compatibleWindow=false;assert(!ks999_detailCanRestoreBarProperty(r));n++;r.compatibleWindow=true;
    r.pluginValueOwned=false;assert(!ks999_detailCanRestoreBarProperty(r));n++;r.pluginValueOwned=true;
    r.sameContext=false;assert(!ks999_detailCanRestoreBarProperty(r));n++;
    printf("detail-presentation-policy: %u assertions pass\n",n);
    return 0;
}
