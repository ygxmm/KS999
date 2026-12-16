#!/usr/bin/env python3
"""Source-level contracts for the startup-mute runtime wiring.

These checks inspect production function bodies and the policy header; they do
not model the implementation or claim target-device behavior.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
M = (ROOT / "Sources/KS999StartupMute.m").read_text()
H = (ROOT / "Hooks/KS999StartupMuteHooks.xm").read_text()
A = (ROOT / "Hooks/KS999Main.xm").read_text()
P = (ROOT / "Headers/KS999StartupMutePolicy.h").read_text()
UI = (ROOT / "Sources/KS999SettingsController.m").read_text()
CONFIG = (ROOT / "Sources/KS999Config.m").read_text()


def _skip_quoted_or_comment(source, i):
    """Return the end of a C/ObjC string, character, or comment, else i."""
    if source.startswith("//", i):
        end = source.find("\n", i + 2)
        return len(source) if end < 0 else end
    if source.startswith("/*", i):
        end = source.find("*/", i + 2)
        return len(source) if end < 0 else end + 2
    if source[i] in "\"'":
        quote, j = source[i], i + 1
        while j < len(source):
            if source[j] == "\\":
                j += 2
            elif source[j] == quote:
                return j + 1
            else:
                j += 1
        return len(source)
    return i


def code(source):
    """Drop comments while retaining literals and executable syntax."""
    out, i = [], 0
    while i < len(source):
        end = _skip_quoted_or_comment(source, i)
        if end != i:
            if source.startswith("//", i) or source.startswith("/*", i):
                out.append(" ")
            else:
                out.append(source[i:end])
            i = end
        else:
            out.append(source[i])
            i += 1
    return "".join(out)


def body(source, signature):
    """Extract one C/ObjC body by balanced braces, ignoring literals/comments."""
    at = source.find(signature)
    if at < 0:
        raise AssertionError("Missing production function/method: " + signature)
    i = at + len(signature)
    while i < len(source):
        end = _skip_quoted_or_comment(source, i)
        if end != i:
            i = end
            continue
        if source[i] == "{":
            break
        i += 1
    else:
        raise AssertionError("Missing body for: " + signature)
    start, depth, i = i + 1, 1, i + 1
    while i < len(source):
        end = _skip_quoted_or_comment(source, i)
        if end != i:
            i = end
            continue
        if source[i] == "{":
            depth += 1
        elif source[i] == "}":
            depth -= 1
            if depth == 0:
                return source[start:i]
        i += 1
    raise AssertionError("Unclosed body: " + signature)


def args_after_call(source, call):
    """Read a call's top-level arguments; tolerate nested calls/casts."""
    match = re.search(r"\b" + re.escape(call) + r"\s*\(", code(source))
    if not match:
        raise AssertionError("Missing call: " + call)
    clean = code(source)
    i, start, depth, args = match.end(), match.end(), 1, []
    while i < len(clean):
        end = _skip_quoted_or_comment(clean, i)
        if end != i:
            i = end
            continue
        c = clean[i]
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                args.append(clean[start:i].strip())
                return args
        elif c == "," and depth == 1:
            args.append(clean[start:i].strip())
            start = i + 1
        i += 1
    raise AssertionError("Unclosed call: " + call)


def all_call_arguments(source, call):
    """Return each matching invocation's top-level arguments."""
    clean = code(source)
    starts = [m.start() for m in re.finditer(r"\b" + re.escape(call) + r"\s*\(", clean)]
    return [args_after_call(clean[start:], call) for start in starts]


def nearest_if_guard(source, index):
    """Return the nearest preceding if-condition in a short local region."""
    clean = code(source)
    candidates = list(re.finditer(r"\bif\s*\(", clean[:index]))
    if not candidates:
        return ""
    match = candidates[-1]
    i, depth, start = match.end(), 1, match.end()
    while i < index and i < len(clean):
        if clean[i] == "(":
            depth += 1
        elif clean[i] == ")":
            depth -= 1
            if depth == 0:
                return clean[start:i]
        i += 1
    return ""


def normalized(source):
    return re.sub(r"\s+", "", code(source))


def hook_block(source):
    match = re.search(r"%hook\s+KS999KwaiStartupMuteManager\b", source)
    if not match:
        raise AssertionError("Missing startup-mute manager hook")
    end = source.find("%end", match.end())
    if end < 0:
        raise AssertionError("Unclosed startup-mute manager hook")
    return source[match.end():end]


class StartupMuteRuntimeContracts(unittest.TestCase):
    def test_optional_module_is_prepared_and_registered_at_process_ctor(self):
        ctor = code(body(A, "%ctor"))
        prepare = all_call_arguments(ctor, "ks999_prepareStartupMute")
        install = all_call_arguments(ctor, "ks999_installStartupMuteHooks")
        self.assertEqual(len(prepare), 1)
        self.assertEqual(len(install), 1)
        self.assertLess(ctor.index("ks999_prepareStartupMute"), ctor.index("ks999_installStartupMuteHooks"))
        installer = code(body(A, "static BOOL ks999_installHooks("))
        self.assertEqual(len(all_call_arguments(installer, "ks999_installStartupMuteHooks")), 1)
        returns = re.findall(r"\breturn\s+([^;]+);", installer)
        self.assertTrue(returns)
        self.assertNotIn("StartupMute", " ".join(returns))
        self.assertNotRegex(installer, r"\bif\s*\([^)]*ks999_installStartupMuteHooks")
        for source in (A, UI, CONFIG):
            self.assertNotRegex(code(source), r"\bks999_startupMute(?:ManualArgument|ForwardManual|BeginInitialization|EndInitialization)\s*\(")

    def test_single_native_initializer_and_manual_takeover_hook(self):
        hook = code(hook_block(H))
        self.assertEqual(len(re.findall(r"(?m)^\s*-\s*\(", hook)), 2)
        self.assertEqual(re.findall(r"%hook\s+(\w+)", code(H)), ["KS999KwaiStartupMuteManager"])
        init = code(body(hook, "- (id)init"))
        self.assertRegex(init, r"KS999StartupMuteInitScope\s+scope\s*;")
        self.assertNotRegex(init, r"\b(?:static|__block|__unsafe_unretained|malloc|calloc|retain|release)\b")
        self.assertEqual(all_call_arguments(init, "ks999_startupMuteBeginInitialization"), [["&scope", "self"]])
        self.assertEqual(all_call_arguments(init, "ks999_startupMuteEndInitialization"), [["&scope", "result", "completed"]])
        self.assertEqual(len(re.findall(r"%orig\b", init)), 1)
        self.assertRegex(init, r"id\s+result\s*=\s*nil\s*;")
        self.assertRegex(init, r"BOOL\s+completed\s*=\s*NO\s*;")
        original = code(body(init, "@try"))
        self.assertRegex(original, r"result\s*=\s*%orig\s*;\s*completed\s*=\s*YES\s*;")
        finally_body = body(init, "@finally")
        self.assertEqual(len(all_call_arguments(finally_body, "ks999_startupMuteEndInitialization")), 1)
        self.assertRegex(init, r"return\s+result\s*;")
        self.assertNotIn("@catch", init)
        manual = code(body(hook, "- (void)setMunualOpen:"))
        capture = re.search(r"const\s+void\s*\*\s*(\w+)\s*=\s*__builtin_extract_return_addr\s*\(\s*__builtin_return_address\s*\(\s*0\s*\)\s*\)\s*;", manual)
        self.assertIsNotNone(capture, "capture the native return address in the setter hook, not a helper")
        args = all_call_arguments(manual, "ks999_startupMuteManualArgument")
        self.assertEqual(args, [["self", "manual", capture.group(1)]])
        self.assertRegex(manual, r"const\s+BOOL\s+forwarded\s*=\s*ks999_startupMuteManualArgument\s*\(")
        self.assertEqual(len(re.findall(r"%orig\b", manual)), 1)
        self.assertRegex(manual, r"%orig\s*\(\s*forwarded\s*,\s*reason\s*\)\s*;")
        self.assertLess(manual.index("ks999_startupMuteManualArgument"), manual.index("%orig"))
        self.assertNotIn("ks999_noteStartupMuteManualOpen", code(H + M))

    def test_fail_closed_exact_runtime_abi(self):
        installer = code(body(H, "BOOL ks999_installStartupMuteHooks("))
        abi = code(body(H, "static BOOL ks999_startupMuteMethod("))
        self.assertNotRegex(installer, r"\bMSHook\w*")
        self.assertRegex(abi, r"cls\s*\?\s*class_getInstanceMethod\s*\(\s*cls\s*,\s*sel\s*\)\s*:\s*NULL")
        self.assertRegex(abi, r"method\s*\?\s*method_getTypeEncoding\s*\(\s*method\s*\)\s*:\s*NULL")
        self.assertRegex(abi, r"return\s+actual\s*&&\s*strcmp\s*\(\s*actual\s*,\s*encoding\s*\)\s*==\s*0")
        checks = all_call_arguments(installer, "ks999_startupMuteMethod")
        self.assertEqual(len(checks), 5)
        expected = {"init": "@16@0:8", "munualOpen": "B16@0:8", "shouldMute": "B16@0:8", "setShouldMute:": "v20@0:8B16", "setMunualOpen:reason:": "v28@0:8B16@20"}
        for selector, encoding in expected.items():
            matching = [args for args in checks if selector in args[1] and args[2] == '"' + encoding + '"']
            self.assertTrue(matching, "missing ABI gate for " + selector)
        self.assertLess(installer.index("return NO;"), installer.index("%init("))
        self.assertLess(installer.index("%init("), installer.index("installed = YES;"))
        self.assertIn('objc_lookUpClass("KSSlideMuteManager")', installer)

    def test_verified_native_producer_callsite_version_and_image_gate(self):
        verified = code(body(M, "static BOOL ks999_isVerifiedAutomaticInitCaller("))
        rejections = [nearest_if_guard(verified, m.start()) for m in re.finditer(r"\breturn\s+NO\s*;", verified)]
        gates = normalized(" ".join(rejections))
        self.assertIn('![bundle.bundleIdentifierisEqualToString:@"com.jiangjia.gif"]', gates)
        for key, value in (("CFBundleVersion", "10118"),):
            self.assertIn('![[bundleobjectForInfoDictionaryKey:@"' + key + '"]isEqualToString:@"' + value + '"]', gates,
                          "normalization must fail closed on a different app build: " + key)
        self.assertIn("!caller", gates)
        self.assertRegex(verified, r"const\s+struct\s+mach_header\s*\*\s*mainHeader\s*=\s*_dyld_get_image_header\s*\(\s*0\s*\)")
        self.assertIn("!mainHeader", gates)
        self.assertRegex(verified, r"pc\s*=\s*\(\s*uintptr_t\s*\)\s*caller")
        self.assertRegex(verified, r"base\s*=\s*\(\s*uintptr_t\s*\)\s*mainHeader")
        final_return = re.findall(r"\breturn\s+([^;]+);", verified)[-1]
        self.assertRegex(final_return, r"pc\s*>=\s*base\s*&&")
        offset = re.search(r"pc\s*-\s*base\s*==\s*\(\s*uintptr_t\s*\)\s*(0[xX][0-9a-fA-F]+)", final_return)
        self.assertIsNotNone(offset, "only the exact image-relative native producer is trusted")
        self.assertEqual(int(offset.group(1), 16), 0x0C95AC38)
        self.assertNotIn("||", final_return)

    def test_stack_tls_main_thread_exact_receiver_and_one_normalization(self):
        header = (ROOT / "Sources/KS999StartupMute.h").read_text()
        fields = code(body(header, "typedef struct KS999StartupMuteInitScope"))
        self.assertRegex(fields, r"void\s*\*\s*receiver\s*;")
        self.assertRegex(fields, r"KS999StartupMuteInitScope\s*\*\s*previous\s*;")
        for field in ("observedManualOpen", "ambiguous", "active"):
            self.assertRegex(fields, r"BOOL\s+" + field + r"\s*;")
        for source in (header, M):
            self.assertRegex(code(source), r"BOOL\s+ks999_startupMuteManualArgument\s*\(\s*id\s+\w+\s*,\s*BOOL\s+\w+\s*,\s*const\s+void\s*\*\s*\w+\s*\)")
        self.assertRegex(code(M), r"static\s+__thread\s+KS999StartupMuteInitScope\s*\*\s*ks999_startupMuteInitScopes\s*;")
        begin = code(body(M, "void ks999_startupMuteBeginInitialization("))
        for fragment in ("scope->previous=previous;", "scope->observedManualOpen=NO;", "scope->ambiguous=previous!=NULL;", "scope->active=YES;", "ks999_startupMuteInitScopes=scope;"):
            self.assertIn(fragment, normalized(begin))
        self.assertRegex(begin, r"for\s*\([^;]*\*\s*(\w+)\s*=\s*previous\s*;\s*\1\s*;\s*\1\s*=\s*\1->previous\s*\)\s*\1->ambiguous\s*=\s*YES")
        self.assertIn("scope->receiver=manager?(__bridgevoid*)manager:NULL;", normalized(begin))
        manual = code(body(M, "BOOL ks999_startupMuteManualArgument("))
        self.assertRegex(manual, r"^\s*if\s*\(\s*!manual\s*\)\s*return\s+NO\s*;")
        self.assertRegex(manual, r"\*\s*scope\s*=\s*ks999_startupMuteInitScopes\s*;")
        forward = all_call_arguments(manual, "ks999_startupMuteForwardManual")
        self.assertEqual(len(forward), 1)
        self.assertEqual(forward[0][:2], ["state", "ks999_isStartupMuteEnabled()"])
        trusted = forward[0][2]
        proof = re.search(r"\b" + re.escape(trusted) + r"\s*=\s*([^;]+);", manual)
        self.assertIsNotNone(proof)
        terms = set(normalized(proof.group(1)).split("&&"))
        self.assertEqual(terms, {"NSThread.isMainThread", "scope", "scope->active", "!scope->ambiguous", "!scope->observedManualOpen", "manager", "scope->receiver==(__bridgevoid*)manager", "ks999_isVerifiedAutomaticInitCaller(nativeCaller)"})
        published = re.search(r"\bif\s*\(([^)]*)\)\s*(?:\{\s*)?scope->observedManualOpen\s*=\s*YES", manual)
        self.assertIsNotNone(published)
        self.assertEqual(set(normalized(published.group(1)).split("&&")), {trusted, "!forwarded"})
        self.assertRegex(manual, r"return\s+forwarded\s*;")
        self.assertIn("@synchronized", manual)
        self.assertNotRegex(manual, r"setShouldMute|setMunualOpen|startupMuteClaim\s*\(")

    def test_exception_nested_or_changed_result_unwinds_without_authorized_claim(self):
        end = code(body(M, "void ks999_startupMuteEndInitialization("))
        n = normalized(end)
        for proof in ("isTop=ks999_startupMuteInitScopes==scope;", "outermost=isTop&&scope->previous==NULL;", "unambiguous=!scope->ambiguous;", "sameReceiver=isTop&&manager&&scope->receiver==(__bridgevoid*)manager;"):
            self.assertIn(proof, n)
        self.assertIn("ks999_startupMuteInitScopes=scope->previous;", n)
        self.assertRegex(end, r"while\s*\(\s*\*link\s*&&\s*\*link\s*!=\s*scope\s*\)")
        self.assertIn("if(*link==scope)*link=scope->previous;", n)
        finish_at = end.index("ks999_finishStartupMuteInitialization")
        before = end[:finish_at]
        for invalidation in ("scope->active=NO;", "scope->ambiguous=YES;", "scope->observedManualOpen=NO;", "scope->receiver=NULL;", "scope->previous=NULL;"):
            self.assertIn(invalidation, normalized(before))
        self.assertRegex(before, r"if\s*\(\s*!isTop\s*\)\s*return\s*;")
        self.assertRegex(before, r"if\s*\(\s*!outermost\s*\)\s*return\s*;")
        rejection = nearest_if_guard(before, before.rfind("ks999_startupMuteClaim"))
        self.assertEqual(set(normalized(rejection).split("||")), {"!completed", "!sameReceiver", "!unambiguous", "!manager"})
        self.assertEqual(all_call_arguments(before, "ks999_startupMuteClaim"), [["&ks999_startupMuteState", "false", "false", "false"]])
        self.assertRegex(before[before.rfind("ks999_startupMuteClaim"):], r"return\s*;")
        self.assertEqual(all_call_arguments(end, "ks999_finishStartupMuteInitialization"), [["manager"]])

    def test_policy_manual_forwarding_and_native_manual_never_exempt(self):
        policy = code(P)
        def parameters(name):
            match = re.search(r"\b" + name + r"\s*\(([^)]*)\)", policy)
            self.assertIsNotNone(match)
            return [re.findall(r"\w+", p)[-1] for p in match.group(1).split(",")]
        self.assertEqual(len(parameters("ks999_startupMuteManualOpen")), 1)
        manual = normalized(body(P, "static inline void ks999_startupMuteManualOpen("))
        self.assertIn("s->manual=true;", manual)
        self.assertIn("s->armed=false;", manual)
        params = parameters("ks999_startupMuteForwardManual")
        self.assertEqual(len(params), 3)
        state, enabled, trusted = params
        forward = code(body(P, "static inline bool ks999_startupMuteForwardManual("))
        suppressions = list(re.finditer(r"\breturn\s+false\s*;", forward))
        self.assertEqual(len(suppressions), 1)
        guard = nearest_if_guard(forward, suppressions[0].start())
        self.assertEqual(set(normalized(guard).split("&&")), {state + "->initialized", state + "->armed", "!" + state + "->consumed", "!" + state + "->manual", enabled})
        trusted_guard = nearest_if_guard(forward, forward.index("if (" + state + "->initialized"))
        self.assertIn(trusted, trusted_guard)

        self.assertEqual(all_call_arguments(forward, "ks999_startupMuteManualOpen"), [[state]])
        self.assertRegex(forward, r"ks999_startupMuteManualOpen\s*\([^)]*\)\s*;\s*return\s+true\s*;")
        self.assertNotRegex(forward, r"->\w+\s*=(?!=)")
        claim_params = parameters("ks999_startupMuteClaim")
        self.assertEqual(len(claim_params), 4)
        state, enabled, native_manual, native_muted = claim_params
        claim = code(body(P, "static inline bool ks999_startupMuteClaim("))
        self.assertNotIn("trusted", claim.lower())
        self.assertIn(state + "->consumed=true;", normalized(claim))
        self.assertIn(state + "->armed=false;", normalized(claim))
        native_branch = re.search(r"\bif\s*\(\s*" + re.escape(native_manual) + r"\s*\)\s*\{([^}]+)\}", claim)
        self.assertIsNotNone(native_branch, "native manual true must always veto, never carry provenance exemption")
        self.assertIn(state + "->manual=true;", normalized(native_branch.group(1)))
        self.assertRegex(native_branch.group(1), r"return\s+false\s*;")
        returns = re.findall(r"\breturn\s+([^;]+);", claim)
        self.assertEqual(set(normalized(returns[-1]).split("&&")), {enabled, "!" + native_muted})

    def test_one_native_post_init_write_and_read_then_manual_reentry_check(self):
        finish = code(body(M, "static void ks999_finishStartupMuteInitialization("))
        claims = all_call_arguments(finish, "ks999_startupMuteClaim")
        self.assertTrue(claims)
        self.assertTrue(all(len(args) == 4 for args in claims))
        eligible = [args for args in claims if "nativeManual" in args[2]]
        self.assertEqual(eligible, [["state", "ks999_isStartupMuteEnabled()", "nativeManual", "nativeMuted"]])
        self.assertNotIn("trusted", finish.lower())
        self.assertIn("@synchronized", finish)
        self.assertRegex(finish, r"if\s*\(\s*!ks999_startupMuteClaim\s*\([^;]+\)\s*\)\s*return\s*;")
        selectors = all_call_arguments(finish, "sel_registerName")
        self.assertEqual([args for args in selectors if args == ['"setShouldMute:"']], [['"setShouldMute:"']])
        self.assertNotIn(['"setMunualOpen:reason:"'], selectors)
        self.assertRegex(finish, r'\)\s*\(\s*manager\s*,\s*sel_registerName\s*\(\s*"setShouldMute:"\s*\)\s*,\s*YES\s*\)')
        reads = list(re.finditer(r'\bread\s*\(\s*manager\s*,\s*sel_registerName\s*\(\s*"munualOpen"\s*\)\s*\)', finish))
        self.assertEqual(len(reads), 2)
        final = reads[-1].end()
        write = finish.index('"setShouldMute:"')
        between = finish[final:write]
        self.assertRegex(between, r"if\s*\(\s*state->manual\s*\)\s*return\s*;")
        self.assertRegex(between, r"if\s*\(\s*finalManual\s*\)\s*\{[^}]*ks999_startupMuteManualOpen\s*\(\s*state\s*\)\s*;\s*return\s*;")
        self.assertNotIn("!", normalized(nearest_if_guard(between, between.find("ks999_startupMuteManualOpen"))))
        self.assertIn("shouldMute", finish)
        self.assertIn("@catch", finish)

    def test_disabled_start_has_no_ticket_and_no_audio_restore_path(self):
        prepare = code(body(M, "void ks999_prepareStartupMute("))
        self.assertEqual(all_call_arguments(prepare, "ks999_startupMuteInitialize"), [["&ks999_startupMuteState", "ks999_isStartupMuteEnabled()"]])
        self.assertIn("@synchronized", prepare)
        initialize = normalized(body(P, "static inline void ks999_startupMuteInitialize("))
        self.assertIn("if(!s||s->initialized)return;", initialize)
        self.assertIn("s->armed=enabledAtLaunch;", initialize)
        source = code(M + H)
        self.assertNotRegex(source, r"AVAudioSession|MPMusicPlayer|MPVolume|setSystemVolume|volumeSlider|setVolume:|setPlayerVolume:|object_setIvar|method_setImplementation|MSHook\w*")
        self.assertNotRegex(source, r"\b(?:NSTimer|dispatch_after|reset|rearm|retry)\b")
        self.assertNotRegex(source, r"setBool:|setObject:|registerDefaults|ks999_setStartupMuteEnabled")
        self.assertNotRegex(source, r"%hook\s+\w*(?:Player|Playlist|Volume|Audio)\w*")
        self.assertNotRegex(source, r"\b(?:play|unmuteWithToken|setSystemVolume|setPlayerVolume)\s*[:(]")


if __name__ == "__main__":
    unittest.main(verbosity=2)
