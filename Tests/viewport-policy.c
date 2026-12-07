#include "KS999ViewportPolicy.h"
#include <assert.h>
#include <stdio.h>

static void close_to(double value, double expected) {
    assert(fabs(value - expected) < 0.00001);
}

int main(void) {
    // 商城现机布局多扣一像素量级的底边，同城、RN 和视频止于栏上沿。
    close_to(ks999_viewportExtension(768, 769, 852), 84);
    close_to(ks999_viewportExtension(769, 769, 852), 83);
    close_to(ks999_viewportExtension(852, 769, 852), 0);
    close_to(ks999_viewportExtension(752, 769, 852), 0);
    close_to(ks999_viewportExtension(769, 769, 769), 0);
    close_to(ks999_viewportExtension(NAN, 769, 852), 0);
    close_to(ks999_viewportExtension(638, 638, 718), 80);
    assert(ks999_mallOwnsBottomOffset(84, 83));
    assert(!ks999_mallOwnsBottomOffset(130, 83));
    assert(!ks999_mallOwnsBottomOffset(0, 83));
    assert(!ks999_mallOwnsBottomOffset(INFINITY, 83));
    close_to(ks999_playerBottomInset(0, 769, 852), 83);
    close_to(ks999_playerBottomInset(12, 769, 852), 95);
    close_to(ks999_playerBottomInset(12, 769, 769), 12);
    close_to(ks999_playerBottomInset(12, 769, 760), 12);
    close_to(ks999_playerBottomInset(12, NAN, 852), 12);
    close_to(ks999_playerBottomInset(800, 769, 852), 800);
    close_to(ks999_adControlAnchorConstant(0, 769, 852), -83);
    close_to(ks999_adControlAnchorConstant(0, 769, 769), 0);
    close_to(ks999_adControlAnchorConstant(-9, 769, 852), -9);
    close_to(ks999_adControlAnchorConstant(-83, 769, 852), -83);
    close_to(ks999_adControlAnchorConstant(0, NAN, 852), 0);
    close_to(ks999_scrollBottomInset(5, 27, 83), 61);
    close_to(ks999_scrollBottomInset(0, 0, 83), 83);
    close_to(ks999_scrollBottomInset(8, 34, 83), 57);
    close_to(ks999_scrollBottomInset(0, 150, 83), 0);
    close_to(ks999_scrollBottomInset(3, NAN, 83), 3);
    // 冷启动：分页先是 852，晚挂载的首卡仍用 769；滑动后的全高卡不用重复计算。
    assert(ks999_mediaViewportNeedsReset(393, 852, 769, 393, 769));
    assert(!ks999_mediaViewportNeedsReset(393, 852, 769, 393, 852));
    assert(!ks999_mediaViewportNeedsReset(393, 852, 769, 393, 740));
    assert(!ks999_mediaViewportNeedsReset(393, 852, 769, 375, 769));
    assert(!ks999_mediaViewportNeedsReset(393, 852, 769, 393, NAN));
    assert(!ks999_mediaViewportNeedsReset(393, 0, 769, 393, 769));
    assert(!ks999_mediaViewportNeedsReset(393, 769, 769, 393, 769));
    assert(!ks999_mediaViewportNeedsReset(393, 852, 851, 393, 851));
    // 关闭或回页：仍属于该表的全高画面按原高度重算，已归还的不处理。
    assert(ks999_mediaViewportNeedsReset(393, 769, 852, 393, 852));
    assert(!ks999_mediaViewportNeedsReset(393, 769, 852, 393, 769));
    for (unsigned height = 40; height <= 110; height++) {
        for (unsigned y = 420; y <= 920; y++) {
            const double bottom = y + height;
            close_to(ks999_viewportExtension(y, y, bottom), height);
            close_to(ks999_viewportExtension(bottom, y, bottom), 0);
            close_to(ks999_viewportExtension(y - 1, y, bottom), height + 1);
            const double inset = ks999_playerBottomInset(12, y, bottom);
            close_to(bottom - inset, y - 12);
            const double anchor = ks999_adControlAnchorConstant(0, y, bottom);
            close_to(bottom + anchor, y);
            close_to(ks999_adControlAnchorConstant(anchor, y, bottom), anchor);
        }
    }
    puts("viewport geometry, reservation and scroll end: pass");
}
