#include "KS999SpeedTipPolicy.h"
#include <assert.h>

int main(void) {
    /* Home videos (10129) have a navigation parent and no Cube ancestor. */
    for (unsigned mask = 0; mask < 16; ++mask) {
        bool selected = KS999SpeedTipNavigationSelected(mask & 1, mask & 2, mask & 4, mask & 8);
        assert(selected == (mask == 7)); /* direct child + top + visible, no modal */
    }
    KS999SpeedTipWriteFacts f = {0};
    assert(!KS999SpeedTipMayRedirect(f)); /* default off */

    f.enabled = true;
    assert(!KS999SpeedTipMayRedirect(f)); /* no selected owner */
    f.ownerCurrent = true;
    assert(!KS999SpeedTipMayRedirect(f)); /* no physical tip binding */
    f.physicalBinding = true;
    assert(KS999SpeedTipMayRedirect(f)); /* first synchronous native write */

    f.alreadyApplied = true;
    assert(!KS999SpeedTipMayRedirect(f)); /* current value is foreign */
    f.currentIsClear = true;
    assert(KS999SpeedTipMayRedirect(f)); /* keep clear, update native baseline */
    f.restoring = true;
    assert(!KS999SpeedTipMayRedirect(f)); /* our restore must pass through */

    assert(!KS999SpeedTipMayRestore(false, true, true, true));
    assert(!KS999SpeedTipMayRestore(true, false, true, true)); /* foreign color wins */
    assert(!KS999SpeedTipMayRestore(true, true, true, false)); /* reparented/rebound */
    assert(!KS999SpeedTipMayRestore(true, true, false, true));
    assert(KS999SpeedTipMayRestore(true, true, true, true));
    /* hasNativeColor distinguishes a valid native nil from no captured value. */
    assert(KS999SpeedTipMayRestore(true, true, true, true));
    /* Raw scene combinations from the accepted native preview. */
    KS999SpeedTipSceneFacts scene = {0};
    assert(KS999SpeedTipSceneEligible(scene));
    scene.cleanScreen = true;
    assert(!KS999SpeedTipSceneEligible(scene));
    scene.speedGetterAvailable = true; scene.longPressSpeed = true;
    assert(KS999SpeedTipSceneEligible(scene));
    scene.commentZoom = true; assert(!KS999SpeedTipSceneEligible(scene));
    scene.commentZoom = false; scene.videoZoom = true;
    assert(!KS999SpeedTipSceneEligible(scene));
    scene.videoZoom = false; scene.updating = true;
    assert(!KS999SpeedTipSceneEligible(scene));
    scene.updating = false; scene.speedGetterAvailable = false;
    assert(!KS999SpeedTipSceneEligible(scene));

    /* Re-show is not authority to relabel foreign or previous-card clear. */
    assert(KS999SpeedTipMayBeginShow(false, true, true, false, false, true));
    assert(KS999SpeedTipMayBeginShow(true, true, true, false, true, true));
    assert(!KS999SpeedTipMayBeginShow(true, false, true, false, true, true));
    assert(!KS999SpeedTipMayBeginShow(true, true, false, false, true, true));
    assert(!KS999SpeedTipMayBeginShow(true, true, true, true, false, true));
    assert(!KS999SpeedTipMayBeginShow(true, true, true, false, true, false));
    return 0;
}
