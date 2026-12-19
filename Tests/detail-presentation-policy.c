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
    // 清屏+拖动：两处清屏读取点共用的唯一例外。基线事实全部为真，任一
    // “必须为真”缺失或“必须为假”出现都必须回到原生黑，不许放宽成全部清屏。
    KS999DetailCleanScreenFacts base={0};
    base.transparentPreference=base.commentHiddenOff=base.cleanScreenMode=true;
    base.dragProgress=base.speedGetterAvailable=true;
    base.sameOwner=base.sameContext=base.uniqueCurrentCard=true;
    base.sameModel=base.sameFeed=base.sameWindow=true;
    assert(ks999_detailCleanScreenDragAllowed(base));n++;
    assert(ks999_detailCleanScreenDragAllowed(base));n++; // 重复判定不改变结论
    // 仅清屏（未拖动）保留原反例；普通页（非清屏）同样拒绝。
    {KS999DetailCleanScreenFacts f=base;f.dragProgress=false;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.cleanScreenMode=false;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    // 关态：透明关、隐藏评论开（隐藏优先）都不借道清屏例外。
    {KS999DetailCleanScreenFacts f=base;f.transparentPreference=false;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.commentHiddenOff=false;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    // 倍速：长按中或 getter 不可用都不能当成拖动。
    {KS999DetailCleanScreenFacts f=base;f.longPressSpeed=true;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.speedGetterAvailable=false;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    // 评论/语音/呈现/更新/缩放任一活动都拒绝。
    {KS999DetailCleanScreenFacts f=base;f.commentZoom=true;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.showingSlideComment=true;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.commentPanel=true;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.voiceInput=true;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.inputFirstResponder=true;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.presenting=true;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.updatingContentLayout=true;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.videoZoom=true;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    // 场景失配：换页/换组件/换卡片/换模型/换feed/换窗口/滚动一律拒绝。
    {KS999DetailCleanScreenFacts f=base;f.sameOwner=false;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.sameContext=false;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.uniqueCurrentCard=false;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.sameModel=false;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.sameFeed=false;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.sameWindow=false;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.scrolling=true;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    // 组合反例：清屏+拖动同时叠加评论、倍速、语音仍必须拒绝。
    {KS999DetailCleanScreenFacts f=base;f.commentZoom=f.showingSlideComment=f.commentPanel=true;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.longPressSpeed=f.updatingContentLayout=true;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
    {KS999DetailCleanScreenFacts f=base;f.voiceInput=f.inputFirstResponder=f.presenting=true;
     assert(!ks999_detailCleanScreenDragAllowed(f));n++;}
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
