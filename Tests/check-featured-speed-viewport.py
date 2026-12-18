"""Static contract checks for the hidden long-press speed viewport lease.

This is source-level wiring evidence, not UIKit/runtime or visual proof. The
companion C test executes the production policy helper from Headers/.
"""
from pathlib import Path
import re
import unittest

P = Path(__file__).resolve().parents[1]
V = (P / "Sources/KS999Viewports.m").read_text()
N = (P / "Headers/KS999ViewportNative.h").read_text()
POLICY = (P / "Headers/KS999ViewportPolicy.h").read_text()
HOOKS = (P / "Hooks/KS999ViewportHooks.xm").read_text()


def section(text, begin, end):
    return text.partition(begin)[2].partition(end)[0]


class SpeedViewportContracts(unittest.TestCase):
    def test_policy_is_production_helper_with_explicit_identity_and_geometry(self):
        self.assertIn("typedef struct {", POLICY)
        for field in (
            "barHidden", "longPressSpeed", "speedGetterAvailable", "hasLease",
            "sameOwner", "sameConfig", "tableAssociation", "sameWindow",
            "sameItem", "sameModel", "sameCell", "sameDetail", "sameIndex",
            "ordinaryDetail", "notImage", "notAd", "configuredSize",
            "tableSize", "hostSize", "barHeight",
        ):
            self.assertIn(field, POLICY)
        self.assertIn("ks999_featuredSpeedViewportLeaseEligible", POLICY)
        self.assertIn("ks999_featuredSpeedViewportLeaseEligible(facts)", V)
        self.assertNotIn("ks999_featuredSpeedViewportLeaseEligibleForRecord", POLICY)
        self.assertIn("facts.tableUntransformed = CGAffineTransformIsIdentity(record.table.transform);", V)
        self.assertIn("!f.tableUntransformed", POLICY)

    def test_only_verified_getter_is_read(self):
        self.assertIn("- (BOOL)kmpIsBeginLongPressSpeed;", N)
        self.assertIn("method_getNumberOfArguments(method) != 2", V)
        self.assertIn('strcmp(method_getTypeEncoding(method), "B16@0:8")', V)
        self.assertIn("[ (KS999KwaiFeaturedDetail *)detail kmpIsBeginLongPressSpeed]".replace("[ ", "["), V)
        self.assertNotRegex(V, r"setKmpIsBeginLongPressSpeed\s*:")
        self.assertNotIn("kmpIsBeginLongPressSpeed:", HOOKS)

    def test_hidden_bar_never_changes_active_strip_contract(self):
        self.assertIn("static CGRect ks999_activeStrip(KS999KwaiCubeBottomBar *bar) {\n    return ks999_bottomStrip(bar, NO);", V)
        update = section(V, "static void ks999_updateViewport(", "// 原生布局结束时")
        self.assertIn("const BOOL holdingClose = CGRectIsNull(strip) && bar.hidden &&", update)
        self.assertIn("BOOL holdingSpeed = NO;", update)
        self.assertIn("ks999_featuredSpeedViewportCanHoldForHost(state, candidate, host)", update)
        self.assertIn("else if (feed && !holdingSpeed) ks999_applyFeed", update)
        self.assertIn("else if (owner && !holdingSpeed) ks999_applyList", update)
        self.assertIn("if (feed && !holdingClose && !holdingSpeed && !CGRectIsNull(strip))", update)
        # The held branch has no full-lease writer, resize, config setter, or
        # alternate hidden-bar discovery path.
        self.assertNotIn("ks999_expandFeed", update)
        self.assertNotIn("ks999_resizeFeed", update)
        self.assertNotIn("browseVCSize", update)
        self.assertNotIn("ks999_bottomStrip(bar, YES)", update)

    def test_anchor_is_weak_identity_and_release_uses_existing_restore(self):
        self.assertIn("@property (nonatomic, strong) KS999FeaturedCommentBinding *speedAnchor;", V)
        self.assertIn("@property (nonatomic, weak) id speedItem;", V)
        self.assertIn("ks999_resolveFeaturedFeedBinding", V)
        self.assertIn("record.speedAnchor = current;", V)
        self.assertIn("record.speedItem = item;", V)
        self.assertIn("The getter can turn true one callback before the native bar hides.", V)
        self.assertIn("ks999_featuredSpeedViewportLeaseEligibleForRecord(state, record, current, item, index, YES)", V)
        restore = section(V, "static void ks999_restoreFeed(", "static void ks999_applyFeed(")
        self.assertIn("ks999_clearSpeedAnchor(record);", restore)
        self.assertIn("if (ownsConfigSize) config.browseVCSize = record.nativeSize;", restore)
        update = section(V, "static void ks999_updateViewport(", "// 原生布局结束时")
        self.assertIn("ks999_restoreFeed(state, previous);", update)

    def test_comment_transaction_remains_first_and_controls_reuse_same_host_gate(self):
        update = section(V, "static void ks999_updateViewport(", "// 原生布局结束时")
        self.assertLess(update.index("holdingClose"), update.index("holdingSpeed"))
        self.assertIn("if (holdingClose) { strip = close.strip; owner = close.binding.selected; }", update)
        expanded = section(V, "static KS999FeedViewport *ks999_expandedFeedForHost(", "CGFloat ks999_livePreviewViewportExtensionForHost")
        self.assertIn("ks999_commentCloseFits(state, close, KS999CommentExpanded)", expanded)
        self.assertIn("ks999_featuredSpeedViewportCanHoldForHost(state, record, host)", expanded)
        self.assertLess(expanded.index("ks999_commentCloseFits"), expanded.index("ks999_featuredSpeedViewportCanHoldForHost"))

    def test_recorded_clean_speed_mapping_keeps_only_existing_speed_lease(self):
        gate = section(V, "static BOOL ks999_featuredSpeedViewportLeaseEligibleForRecord(",
                       "static BOOL ks999_bindFeaturedSpeedAnchor(")
        self.assertIn("facts.cleanScreenMode = detail.isInZoomInCleanScreenMode;", gate)
        ordinary = gate.partition("facts.ordinaryDetail =")[2].partition("facts.video =")[0]
        self.assertNotIn("!detail.isInZoomInCleanScreenMode", ordinary)
        self.assertIn("!followDetail.isInCommentVideoZoomingMode", ordinary)
        self.assertIn("!ks999_videoZooming(detail)", ordinary)
        self.assertIn("(f.cleanScreenMode && !f.longPressSpeed)", POLICY)

    def test_no_new_ui_hook_or_backdrop_writer(self):
        # v51 itself added no UI hook. A later, separately reviewed increment may
        # hook exactly one private tip class; the viewport/media classes stay unhooked.
        self.assertEqual(re.findall(r"%hook\s+(KS999KwaiSpeed\w*)", HOOKS),
                         ["KS999KwaiSpeedTip"])
        self.assertNotIn("setHidden:", V)
        self.assertNotIn("backgroundColor =", V)
        self.assertNotIn("setIsBeginLongPressSpeed", V)
        self.assertNotIn("setNeedsLayout", section(V, "static void ks999_updateViewport(", "// 原生布局结束时"))

    def test_companion_production_test_covers_required_inputs(self):
        c = (P / "Tests/featured-speed-viewport-policy.c").read_text()
        self.assertIn('#include "KS999ViewportPolicy.h"', c)
        for token in ("hasLease", "restored", "speedGetterAvailable", "sameOwner", "sameConfig",
                      "sameWindow", "sameModel", "sameCell", "sameDetail", "sameIndex",
                      "notImage", "notAd", "configuredSize", "tableSize", "hostSize"):
            self.assertIn(token, c)
        self.assertIn("ks999_featuredSpeedViewportLeaseEligible", c)


if __name__ == "__main__":
    unittest.main(verbosity=2)
