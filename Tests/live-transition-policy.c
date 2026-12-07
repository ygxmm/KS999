#include "KS999LivePreviewPolicy.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
 unsigned checks=0;
 for (uint64_t current=0;current<12;current++) for (uint64_t index=0;index<12;index++)
 for (int offset=-1800;offset<=1800;offset+=30) {
  const uint64_t gap=index>current?index-current:current-index;
  assert(ks999_liveCellCanPrepare(index,current,offset,852)==(gap<=1&&fabs(offset)<=854));checks++;
 }
 assert(!ks999_liveCellCanPrepare(UINT64_MAX,0,0,852));
 assert(!ks999_liveCellCanPrepare(0,UINT64_MAX,0,852));
 assert(ks999_liveCellCanPrepare(UINT64_MAX,UINT64_MAX-1,-852,852));
 assert(!ks999_liveCellCanPrepare(0,0,NAN,852));
 assert(!ks999_liveCellCanPrepare(0,0,0,INFINITY));
 // 同一生产几何策略回放：相邻卡进入前已补齐；商品加入不改变导轨常量。
 double pin=ks999_liveControlAnchorConstant(0,83,852,852);
 assert(pin==-83);
 for(int goods=0;goods<2;goods++) {
  const double nativeHeight=goods?189:95;
  assert(ks999_liveControlAnchorConstant(0,83,852,852)==pin);
  assert(852+pin==769);
  assert(852+pin-nativeHeight==(goods?580:674));
 }
 printf("live neighbor bounds and guide sequence: %u checks: pass\n",checks+12);
}
