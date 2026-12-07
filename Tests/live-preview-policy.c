#include "KS999LivePreviewPolicy.h"
#include <assert.h>
#include <stdio.h>
static unsigned checks;
static void eq(double a,double b){assert(isnan(a)?isnan(b):fabs(a-b)<1e-8);checks++;}
int main(void){
    eq(ks999_liveControlAnchorConstant(0,83,852,852),-83);
    eq(ks999_liveControlAnchorConstant(0,83,852,818),-49);
    eq(ks999_liveControlAnchorConstant(0,83,852,769),0);
    eq(ks999_liveControlAnchorConstant(0,83,852,732),0);
    eq(ks999_liveControlAnchorConstant(-34,83,852,818),-83);
    eq(ks999_liveControlAnchorConstant(0,0,852,852),0);
    eq(ks999_liveControlAnchorConstant(0,83,80,80),0);
    eq(ks999_liveControlAnchorConstant(4,83,852,852),4);
    eq(ks999_liveControlAnchorConstant(-900,83,852,852),-900);
    eq(ks999_liveControlAnchorConstant(0,NAN,852,852),0);
    eq(ks999_liveControlAnchorConstant(0,83,852,INFINITY),0);
    eq(ks999_liveControlAnchorConstant(NAN,83,852,852),NAN);
    for(unsigned height=640;height<=1024;height+=64)for(unsigned ext=49;ext<=100;ext+=17)
    for(unsigned gh=0;gh<=120;gh+=10)for(unsigned gap=0;gap<=40;gap+=10){
        double native=-(double)gap,top=height-gap-gh;
        double expected=native-fmax(0,(double)ext-(gap+gh));
        eq(ks999_liveControlAnchorConstant(native,ext,height,top),expected);
        double current=native,applied=0;int owned=0;
        for(unsigned pass=0;pass<20;pass++){
            double original=owned&&current==applied?native:current;
            double corrected=ks999_liveControlAnchorConstant(original,ext,height,height+original-gh);
            current=applied=corrected;owned=1;
            eq(current,expected);
        }
        /* 关态归还只恢复本插件当前仍持有的值；外部写入不被覆盖。 */
        if(current==applied)current=native;
        eq(current,native);
        current=-25;
        if(current==expected)current=native;
        eq(current,expected==-25?native:-25);
    }
    /* 现场主播信息、底卡与封面同源导轨移动83，渲染尺寸不参与。 */
    const double delta=ks999_liveControlAnchorConstant(0,83,852,852);
    eq(852+delta,769);eq(663+delta,580);eq(758+delta,675);eq(580+delta,497);
    printf("live preview guide geometry, repeated layout and restore: %u checks: pass\n",checks);
    return 0;
}
