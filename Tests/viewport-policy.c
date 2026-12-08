#include "KS999ViewportPolicy.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>

// 主机 fixture 只投影 UIKit 身份/父链/窗口；决策调用生产头中的同一个函数。
typedef struct PlayerOwnerView {
    struct PlayerOwnerView *parent;
    const void *window;
    bool exactPagesClass;
} PlayerOwnerView;

static bool fixture_player_belongs(PlayerOwnerView *media, PlayerOwnerView *player, PlayerOwnerView *photoPages) {
    bool inPages = false;
    for (PlayerOwnerView *parent = player->parent; parent; parent = parent->parent) {
        if (parent == photoPages) { inPages = true; break; }
    }
    return ks999_featuredPlayerBelongsToMedia(media, player->parent, media->window, player->window,
        photoPages, photoPages ? photoPages->parent : NULL, photoPages ? photoPages->window : NULL,
        photoPages && photoPages->exactPagesClass, inPages);
}

static void expect_owner(const char *name, bool expected, PlayerOwnerView *media,
                         PlayerOwnerView *player, PlayerOwnerView *photoPages) {
    const bool actual = fixture_player_belongs(media, player, photoPages);
    if (actual != expected) {
        fprintf(stderr, "FAIL %s: expected %d, got %d\n", name, expected, actual);
        exit(1);
    }
    printf("PASS %s\n", name);
}

static void player_ownership(void) {
    int window = 0, otherWindow = 0;
    PlayerOwnerView media = {NULL, &window, false};
    PlayerOwnerView pages = {&media, &window, true};
    PlayerOwnerView wrapper = {&pages, &window, false};
    PlayerOwnerView container = {&wrapper, &window, false};
    PlayerOwnerView player = {&container, &window, false};
    PlayerOwnerView direct = {&media, &window, false};
    PlayerOwnerView otherMedia = {NULL, &window, false};
    PlayerOwnerView foreignPages = {&media, &window, true};
    PlayerOwnerView otherPhotoPages = {&otherMedia, &window, true};
    expect_owner("direct path unchanged", true, &media, &direct, NULL);
    // PID22085 实测父链：player -> sideslip -> wrapper -> photo.photoPagesView -> media。
    assert(player.parent != &media); // 旧生产 direct-predicate 必拒绝该实际场景。
    expect_owner("observed native pages subtree", true, &media, &player, &pages);
    expect_owner("foreign sibling pages identity", false, &media, &player, &foreignPages);
    expect_owner("another photo pages identity", false, &media, &player, &otherPhotoPages);
    expect_owner("missing photo pages", false, &media, &player, NULL);
    pages.parent = &otherMedia;
    expect_owner("owned pages not in media", false, &media, &player, &pages);
    pages.parent = &media;
    player.parent = &foreignPages;
    expect_owner("player outside owned pages", false, &media, &player, &pages);
    player.parent = &container;
    pages.exactPagesClass = false;
    expect_owner("unknown or subclass pages", false, &media, &player, &pages);
    pages.exactPagesClass = true;
    player.window = &otherWindow;
    expect_owner("player foreign window", false, &media, &player, &pages);
    player.window = &window;
    pages.window = &otherWindow;
    expect_owner("pages foreign window", false, &media, &player, &pages);
    pages.window = &window;
    media.window = &otherWindow;
    expect_owner("media foreign window", false, &media, &player, &pages);
    media.window = player.window = pages.window = NULL;
    expect_owner("all detached windows", false, &media, &player, &pages);
    expect_owner("direct preserves detached admission", true, &media, &direct, &pages);
    media.window = player.window = pages.window = &window;
    pages.window = NULL;
    expect_owner("pages detached window", false, &media, &player, &pages);
    pages.window = &window;
    wrapper.parent = &media;
    expect_owner("unknown nested tree", false, &media, &player, &pages);
    wrapper.parent = &pages;
    // 同一生产准入接既有冷启动及恢复几何门；不引入独立恢复写者。
    assert(fixture_player_belongs(&media, &player, &pages) &&
        ks999_mediaViewportNeedsReset(393, 852, 769, 393, 769));
    assert(fixture_player_belongs(&media, &player, &pages) &&
        ks999_mediaViewportNeedsReset(393, 769, 852, 393, 852));
    assert(!ks999_featuredPlayerBelongsToMedia(NULL, NULL, NULL, NULL, NULL, NULL, NULL, false, false));
}

static void close_to(double value, double expected) {
    assert(fabs(value - expected) < 0.00001);
}

int main(void) {
    player_ownership();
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
