#!/usr/bin/env python3
"""Offline media-selection regression replay; not an iOS/PhotoKit test.

The small C fixture replays the production selection rules and includes the
real portable quality comparator. Source contracts bind the fixture's fallback,
VIP, hidden/slice, and highest-tier rules to KS999MediaPlan.m.
"""
from pathlib import Path
import os
import shlex
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
PLAN_PATH = ROOT / "Sources/KS999MediaPlan.m"
HEADER_DIR = ROOT / "Headers"


def function_body(source, signature):
    """Return a C/ObjC function body, skipping braces in comments and strings."""
    start = source.find(signature)
    if start < 0:
        raise AssertionError(f"missing production function: {signature}")
    opening = source.find("{", start + len(signature))
    if opening < 0:
        raise AssertionError(f"missing body for production function: {signature}")
    i, depth, state, escaped = opening, 0, "code", False
    while i < len(source):
        ch = source[i]
        nxt = source[i + 1] if i + 1 < len(source) else ""
        if state == "line":
            if ch == "\n":
                state = "code"
        elif state == "block":
            if ch == "*" and nxt == "/":
                state = "code"
                i += 1
        elif state in ("string", "char"):
            if escaped:
                escaped = False
            elif ch == "\\":
                escaped = True
            elif (state == "string" and ch == '"') or (state == "char" and ch == "'"):
                state = "code"
        elif ch == "/" and nxt == "/":
            state = "line"
            i += 1
        elif ch == "/" and nxt == "*":
            state = "block"
            i += 1
        elif ch == '"':
            state = "string"
        elif ch == "'":
            state = "char"
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return source[opening + 1:i]
        i += 1
    raise AssertionError(f"unclosed production function: {signature}")


C_REPLAY = r'''#include <stdio.h>
#include <string.h>
#include "KS999ShareSavePolicy.h"

#define MAX_ITEMS 12
#define MAX_REPS 8
#define MAX_BACKUPS 4

typedef struct { const char *v[MAX_ITEMS]; size_t n; } URLs;
typedef struct {
    KS999Quality q;
    const char *url;
    const char *backup[MAX_BACKUPS];
    size_t backup_n;
    int hidden;
    int has_slice;
} Rep;
typedef struct {
    int present;
    int vip;
    Rep reps[MAX_REPS];
    size_t n;
} Stream;
typedef struct {
    Stream stream;
    URLs main_urls;
    URLs h265_urls;
    const char *single_url;
} Meta;
typedef struct { URLs urls; int denied; } Result;

#define CHECK(x) do { if (!(x)) { \
    fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #x); return 1; \
} } while (0)
#define Q(w,h,b) ((KS999Quality){(w),(h),(b),0,0,0,0})

static int blocked_video_url(const char *url) {
    static const char *const blocked[] = {
        "m3u8", "m3u", "mpd", "m4s", "ts", "m4a", "mp3", "aac"
    };
    const char *slash = strrchr(url, '/');
    const char *dot = strrchr(url, '.');
    size_t i;
    if (!dot || (slash && dot < slash)) return 0;
    for (i = 0; i < sizeof(blocked) / sizeof(blocked[0]); ++i)
        if (strcmp(dot + 1, blocked[i]) == 0) return 1;
    return 0;
}
static void add_url(URLs *out, const char *url) {
    size_t i;
    if (!url || blocked_video_url(url)) return;
    for (i = 0; i < out->n; ++i)
        if (strcmp(out->v[i], url) == 0) return;
    if (out->n < MAX_ITEMS) out->v[out->n++] = url;
}
static void add_rep(URLs *out, const Rep *rep) {
    size_t i;
    if (rep->hidden || rep->has_slice) return;
    add_url(out, rep->url);
    for (i = 0; i < rep->backup_n; ++i) add_url(out, rep->backup[i]);
}
static void union_urls(URLs *out, const URLs *more) {
    size_t i;
    for (i = 0; i < more->n; ++i) add_url(out, more->v[i]);
}
static Result select_video(const Meta *meta) {
    Result result = {{{0}, 0}, 0};
    KS999Quality best = {0, 0, 0, 0, 0, 0, 0};
    int have_best = 0;
    size_t i;
    if (meta->stream.present && meta->stream.vip) {
        result.denied = 1;
        return result;
    }
    if (meta->stream.present) {
        for (i = 0; i < meta->stream.n; ++i) {
            const Rep *rep = &meta->stream.reps[i];
            int order = result.urls.n ? ks999_compareQuality(rep->q, best) : -1;
            URLs files = {{0}, 0};
            add_rep(&files, rep);
            if (order > 0 || files.n == 0) continue;
            if (order < 0) {
                result.urls.n = 0;
                best = rep->q;
                have_best = 1;
            }
            union_urls(&result.urls, &files);
        }
    }
    (void)have_best;
    if (result.urls.n) return result;
    union_urls(&result.urls, &meta->main_urls);
    if (!result.urls.n) union_urls(&result.urls, &meta->h265_urls);
    if (!result.urls.n) add_url(&result.urls, meta->single_url);
    return result;
}
static int exactly(const Result *r, size_t n, const char *const *expected) {
    size_t i;
    if (r->denied || r->urls.n != n) return 0;
    for (i = 0; i < n; ++i)
        if (strcmp(r->urls.v[i], expected[i]) != 0) return 0;
    return 1;
}
static int replay(void) {
    Meta m = {0}; Result r;
    const char *fallback[] = {"https://cdn/main-a.mp4", "https://cdn/main-b.mp4"};

    /* v72 incident: all three representations are sliced playlists; use both
       ordinary main files, and never return a playlist as a video file. */
    m.stream.present = 1; m.stream.n = 3;
    m.stream.reps[0] = (Rep){Q(640,360,300), "https://cdn/360.m3u8", {0}, 0, 0, 1};
    m.stream.reps[1] = (Rep){Q(1280,720,900), "https://cdn/720.m3u8", {0}, 0, 0, 1};
    m.stream.reps[2] = (Rep){Q(1920,1080,1800), "https://cdn/1080.m3u8", {0}, 0, 0, 1};
    m.main_urls.v[0] = fallback[0]; m.main_urls.v[1] = fallback[1]; m.main_urls.n = 2;
    r = select_video(&m);
    CHECK(exactly(&r, 2, fallback));

    /* A direct best tier is exclusive; it must not mix main-file URLs. */
    m = (Meta){0}; m.stream.present = 1; m.stream.n = 2;
    m.stream.reps[0] = (Rep){Q(1280,720,900), "https://cdn/720.mp4", {0}, 0, 0, 0};
    m.stream.reps[1] = (Rep){Q(1920,1080,1800), "https://cdn/1080.mp4", {0}, 0, 0, 0};
    m.main_urls.v[0] = fallback[0]; m.main_urls.n = 1;
    r = select_video(&m);
    { const char *want[] = {"https://cdn/1080.mp4"}; CHECK(exactly(&r, 1, want)); }

    /* Hidden highest tier is ignored; visible lower direct tier remains usable. */
    m = (Meta){0}; m.stream.present = 1; m.stream.n = 2;
    m.stream.reps[0] = (Rep){Q(1280,720,900), "https://cdn/visible-720.mp4", {0}, 0, 0, 0};
    m.stream.reps[1] = (Rep){Q(1920,1080,1800), "https://cdn/hidden-1080.mp4", {0}, 0, 1, 0};
    r = select_video(&m);
    { const char *want[] = {"https://cdn/visible-720.mp4"}; CHECK(exactly(&r, 1, want)); }

    /* Explicit VIP restriction denies selection, without main-file fallback. */
    m = (Meta){0}; m.stream.present = 1; m.stream.vip = 1;
    m.main_urls.v[0] = fallback[0]; m.main_urls.n = 1;
    r = select_video(&m); CHECK(r.denied && r.urls.n == 0);

    /* A higher tier with no direct address cannot erase a lower usable tier. */
    m = (Meta){0}; m.stream.present = 1; m.stream.n = 2;
    m.stream.reps[0] = (Rep){Q(1280,720,900), "https://cdn/720.mp4", {0}, 0, 0, 0};
    m.stream.reps[1] = (Rep){Q(1920,1080,1800), NULL, {0}, 0, 0, 0};
    r = select_video(&m);
    { const char *want[] = {"https://cdn/720.mp4"}; CHECK(exactly(&r, 1, want)); }

    /* Same-tier backups are kept, and repeated URLs are emitted once. */
    m = (Meta){0}; m.stream.present = 1; m.stream.n = 2;
    m.stream.reps[0] = (Rep){Q(1920,1080,1800), "https://cdn/a.mp4",
        {"https://cdn/b.mp4", "https://cdn/a.mp4"}, 2, 0, 0};
    m.stream.reps[1] = (Rep){Q(1920,1080,1800), "https://cdn/b.mp4", {0}, 0, 0, 0};
    r = select_video(&m);
    { const char *want[] = {"https://cdn/a.mp4", "https://cdn/b.mp4"}; CHECK(exactly(&r, 2, want)); }

    /* Empty stream/main tiers fall through in order; no usable address is empty. */
    m = (Meta){0}; m.stream.present = 1;
    m.h265_urls.v[0] = "https://cdn/h265-a.mp4"; m.h265_urls.n = 1;
    r = select_video(&m);
    { const char *want[] = {"https://cdn/h265-a.mp4"}; CHECK(exactly(&r, 1, want)); }
    m = (Meta){0}; m.single_url = "https://cdn/single.mp4";
    r = select_video(&m);
    { const char *want[] = {"https://cdn/single.mp4"}; CHECK(exactly(&r, 1, want)); }
    m = (Meta){0}; r = select_video(&m); CHECK(!r.denied && r.urls.n == 0);

    /* Main-file HLS/audio entries are filtered rather than called video files. */
    m = (Meta){0}; m.main_urls.v[0] = "https://cdn/list.m3u8";
    m.main_urls.v[1] = "https://cdn/audio.m4a";
    m.main_urls.v[2] = "https://cdn/video.mp4"; m.main_urls.n = 3;
    r = select_video(&m);
    { const char *want[] = {"https://cdn/video.mp4"}; CHECK(exactly(&r, 1, want)); }
    puts("C replay: 9 media-selection scenarios passed");
    return 0;
}
int main(void) { return replay(); }
'''


class ProductionBranchContracts(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.plan = PLAN_PATH.read_text(encoding="utf-8")

    def test_sliced_hidden_vip_and_quality_rules_are_bound_to_production(self):
        direct = function_body(self.plan, "static BOOL directRep(id item)")
        stream = function_body(self.plan, "static BOOL appendStream(")
        self.assertIn('if (hidden && (![hidden respondsToSelector:@selector(boolValue)] || [hidden boolValue])) return NO;', direct)
        self.assertIn('return !slices || ([slices isKindOfClass:NSString.class] && ![slices length]);', direct)
        self.assertIn('if (!named(stream,@"KSVideoStream")) return NO;', stream)
        self.assertNotIn('useVipRep', stream)
        self.assertIn("ks999_compareQuality(rank,best)", stream)
        self.assertIn("if (order > 0) continue;", stream)
        self.assertIn("if (order < 0)", stream)
        self.assertIn("[urls removeAllObjects];", stream)
        self.assertIn("best = rank;", stream)
        self.assertIn("appendURLs(files, rep, YES)", stream)
        self.assertIn("if (!files.count) continue;", stream)
        self.assertIn("[urls unionOrderedSet:files]", stream)

    def test_main_fallback_is_after_stream_and_is_ordered_non_mixing(self):
        body = function_body(self.plan, "static NSArray *videoFiles(id feed, id meta, BOOL *knownSize)")
        stream_call = 'appendStream(urls,field(meta,@"videoStream"),knownSize)'
        official = 'appendOfficialDownload(urls, feed, YES)'
        one = 'appendURLs(urls,field(feed,@"ks_playableAVResourceURL"),YES)'
        playable = 'appendURLs(urls,field(feed,@"ks_playableAVResourceURLs"),YES)'
        stream_urls = 'appendURLs(urls,field(field(meta,@"videoStream"),@"urls"),YES)'
        primary = 'appendURLs(urls,field(meta,@"main_mv_urls"),YES)'
        h265 = 'appendURLs(urls,field(meta,@"main_mv_urls_h265"),YES)'
        single = 'appendURLs(urls,field(meta,@"main_mv_url"),YES)'
        self.assertIn(stream_call, body)
        self.assertLess(body.index(stream_call), body.index(official))
        self.assertLess(body.index(official), body.index(one))
        self.assertLess(body.index(one), body.index(playable))
        self.assertLess(body.index(playable), body.index(stream_urls))
        self.assertLess(body.index(stream_urls), body.index(primary))
        self.assertLess(body.index("if (urls.count) return urls.array;"), body.index(primary))
        self.assertLess(body.index(primary), body.index(h265))
        self.assertLess(body.index(h265), body.index(single))
        self.assertIn("if (!urls.count)", body[body.index(primary):body.index(h265)])
        self.assertIn("if (!urls.count)", body[body.index(h265):body.index(single)])
        self.assertIn('return @[];', body[:body.index(official)])


class ExecutableSelectionReplay(unittest.TestCase):
    def test_production_comparator_and_cross_platform_c_fixture(self):
        cc = shlex.split(os.environ.get("CC", "cc"))
        if not cc or not shutil.which(cc[0]):
            self.skipTest("a C compiler (cc/clang) is required for the replay")
        with tempfile.TemporaryDirectory(prefix="ks999-media-replay-") as tmp:
            c_file = Path(tmp) / "replay.c"
            binary = Path(tmp) / "replay"
            c_file.write_text(C_REPLAY, encoding="utf-8")
            build = subprocess.run(
                cc + ["-std=c99", "-Wall", "-Wextra", "-Werror", "-I", str(HEADER_DIR),
                      str(c_file), "-o", str(binary)],
                text=True, capture_output=True, check=False,
            )
            self.assertEqual(build.returncode, 0, build.stdout + build.stderr)
            run = subprocess.run([str(binary)], text=True, capture_output=True, check=False)
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
            self.assertIn("9 media-selection scenarios passed", run.stdout)


if __name__ == "__main__":
    unittest.main()
