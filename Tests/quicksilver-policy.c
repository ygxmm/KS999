/* 独立启动策略直接调用生产头；原生输出oracle来自同版两次实测。 */
#include "KS999QuicksilverPolicy.h"
#include "KS999DetailCanvasPolicy.h"
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
static unsigned checks;
static void expect(const char *name, bool actual, bool wanted) {
    checks++;
    if (actual!=wanted) {fprintf(stderr,"FAIL %s actual=%d wanted=%d\n",name,actual,wanted);exit(1);}
}
static KS999QuicksilverFacts observed(void) {
    KS999QuicksilverFacts f={
        .enabled=true,.mainThread=true,.exactOwner=true,.ownsWindow=true,.ownsPlayer=true,.ownsBar=true,
        .sameBinding=true,.ordinaryVideo=true,.nonDuo=true,.phone=true,.sameConfig=true,.sameModelFeed=true,
        .temporaryInput=true,.fullScreenPhone=true,.width=393,.height=852,
        .nativeWidth=393,.nativeHeight=769,.configSlideWidth=393,.configSlideHeight=769,.bottom=83,
        .barWidth=393,.barTop=769,.barHeight=83,.sourceWidth=393,.sourceHeight=769,.sourceBottom=83};
    return f;
}
static void production_red_green(void) {
    KS999QuicksilverFacts f=observed();
    double temporaryHeight=f.sourceHeight;
#ifdef KS999_QS_BASELINE
    /* v5真实详情准入：QS不是导航栈顶browse，输入透明false且source为769。 */
    KS999DetailCanvasFacts old={true,true,false,true,false,true,393,852,393,769,83,83};
    bool consumed=false;
    if (ks999_detailCanvasTakeInput(&consumed,true,ks999_detailCanvasCanNormalize(old))) temporaryHeight=852;
#else
    bool consumed=false;
    if (ks999_quicksilverTakeInput(&consumed,f)) temporaryHeight=f.height;
#endif
    /* 实测最小试验：只把临时slide改为852，native info/player首帧就为852。 */
    expect("observed QS temporary canvas must be full",temporaryHeight==852,true);
}
#ifndef KS999_QS_BASELINE
static void rejection_matrix(void) {
    KS999QuicksilverFacts base=observed();
    expect("actual native QS source eligible",ks999_quicksilverCanNormalize(base),true);
    size_t positive[]={offsetof(KS999QuicksilverFacts,enabled),offsetof(KS999QuicksilverFacts,mainThread),
        offsetof(KS999QuicksilverFacts,exactOwner),offsetof(KS999QuicksilverFacts,ownsWindow),
        offsetof(KS999QuicksilverFacts,ownsPlayer),offsetof(KS999QuicksilverFacts,ownsBar),
        offsetof(KS999QuicksilverFacts,sameBinding),offsetof(KS999QuicksilverFacts,ordinaryVideo),
        offsetof(KS999QuicksilverFacts,nonDuo),offsetof(KS999QuicksilverFacts,phone),
        offsetof(KS999QuicksilverFacts,sameConfig),offsetof(KS999QuicksilverFacts,sameModelFeed),
        offsetof(KS999QuicksilverFacts,temporaryInput),offsetof(KS999QuicksilverFacts,fullScreenPhone)};
    for(unsigned i=0;i<sizeof(positive)/sizeof(*positive);i++) {
        KS999QuicksilverFacts f=base;*(bool *)((char *)&f+positive[i])=false;
        expect("foreign/off/unknown context must pass through",ks999_quicksilverCanNormalize(f),false);
    }
    size_t negative[]={offsetof(KS999QuicksilverFacts,returned),offsetof(KS999QuicksilverFacts,fallback),
        offsetof(KS999QuicksilverFacts,configTransparent),offsetof(KS999QuicksilverFacts,inputTransparent)};
    for(unsigned i=0;i<sizeof(negative)/sizeof(*negative);i++) {
        KS999QuicksilverFacts f=base;*(bool *)((char *)&f+negative[i])=true;
        expect("handoff or unobserved mode passes through",ks999_quicksilverCanNormalize(f),false);
    }
    size_t numbers[]={offsetof(KS999QuicksilverFacts,width),offsetof(KS999QuicksilverFacts,height),
        offsetof(KS999QuicksilverFacts,nativeWidth),offsetof(KS999QuicksilverFacts,nativeHeight),
        offsetof(KS999QuicksilverFacts,configSlideWidth),offsetof(KS999QuicksilverFacts,configSlideHeight),
        offsetof(KS999QuicksilverFacts,bottom),offsetof(KS999QuicksilverFacts,barWidth),
        offsetof(KS999QuicksilverFacts,barTop),offsetof(KS999QuicksilverFacts,barHeight),
        offsetof(KS999QuicksilverFacts,sourceWidth),offsetof(KS999QuicksilverFacts,sourceHeight),
        offsetof(KS999QuicksilverFacts,sourceBottom)};
    for(unsigned i=0;i<sizeof(numbers)/sizeof(*numbers);i++) {
        KS999QuicksilverFacts f=base;*(double *)((char *)&f+numbers[i])=NAN;
        expect("nonfinite geometry rejected",ks999_quicksilverCanNormalize(f),false);
        f=base;*(double *)((char *)&f+numbers[i])+=4;
        expect("unmatched geometry rejected",ks999_quicksilverCanNormalize(f),false);
    }
    KS999QuicksilverFacts f=base; f.width=852;f.height=393;
    expect("landscape untouched",ks999_quicksilverCanNormalize(f),false);
    f=base; f.sourceHeight=852;
    expect("already full temporary input untouched",ks999_quicksilverCanNormalize(f),false);
    f=base; f.bottom=0;
    expect("no native reservation untouched",ks999_quicksilverCanNormalize(f),false);
}
static void consumption_and_nesting(void) {
    KS999QuicksilverFacts f=observed();bool outer=false,inner=false,detail=false;
    f.sameModelFeed=false;
    expect("foreign model does not consume",ks999_quicksilverTakeInput(&outer,f),false);
    expect("unmatched input left slot available",outer,false);
    f=observed();
    expect("first eligible input consumes",ks999_quicksilverTakeInput(&outer,f),true);
    expect("duplicate same call rejected",ks999_quicksilverTakeInput(&outer,f),false);
    expect("nested QS has independent slot",ks999_quicksilverTakeInput(&inner,f),true);
    expect("outer still consumed after inner",ks999_quicksilverTakeInput(&outer,f),false);
    expect("detail slot unchanged",detail,false);
    expect("missing slot rejected",ks999_quicksilverTakeInput(NULL,f),false);
    for (unsigned h=700;h<1100;h+=13) {
        for (unsigned b=40;b<=100;b+=5) {
            f=observed();f.height=h;f.nativeHeight=h-b;f.configSlideHeight=h-b;
            f.bottom=b;f.barTop=h-b;f.barHeight=b;f.sourceHeight=h-b;f.sourceBottom=b;
            expect("actual-size—not83or852—geometry",ks999_quicksilverCanNormalize(f),true);
        }
    }
}
#endif
int main(void) {
    production_red_green();
#ifndef KS999_QS_BASELINE
    rejection_matrix();consumption_and_nesting();
#endif
    printf("quicksilver production policy: %u checks passed\n",checks);
    return 0;
}
