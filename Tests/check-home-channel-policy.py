#!/usr/bin/env python3
"""SOURCE CONTRACT + INDEPENDENT PYTHON MODEL ONLY; never executes the C helper.
Run: python3 -B Tests/check-home-channel-policy.py
No compiler, ctypes, subprocess, native bridge, device or runtime integration.
The model uses signed 64-bit examples; C accepts the platform's long long domain.
Passing text/model checks is NOT C compilation or production execution evidence.
"""
from itertools import permutations
from pathlib import Path
import re
import unittest

HEADER = Path(__file__).resolve().parents[1] / 'Headers/KS999HomeChannelPolicy.h'
SOURCE = HEADER.read_text(encoding='utf-8')
CODE = re.sub(r'/\*.*?\*/|//[^\n]*', '', SOURCE, flags=re.S)
SIGNATURE = (
    r'static\s+inline\s+bool\s+ks999_homeChannelPlan\s*\('
    r'const\s+long\s+long\s*\*ids,\s*const\s+bool\s*\*hidden,\s*'
    r'size_t\s+count,\s*long\s+long\s+current_id,\s*'
    r'size_t\s*\*kept_indices,\s*size_t\s+capacity,\s*'
    r'size_t\s*\*kept_count\s*\)\s*\{')
BODY = CODE[CODE.index('    if (!ids'):CODE.rindex('}')]


class SourceContract(unittest.TestCase):
    """Structural assertions only, not a C parser, compiler or executor."""

    def test_single_exact_pure_c_entry_and_standard_headers(self):
        self.assertRegex(CODE, SIGNATURE)
        self.assertEqual(CODE.count('static inline'), 1)
        self.assertEqual(re.findall(r'#include\s*<([^>]+)>', CODE),
                         ['stdbool.h', 'stddef.h'])
        self.assertNotIn('#import', CODE)
        self.assertIn('#ifndef KS999_HOME_CHANNEL_POLICY_H', CODE)
        prefix = CODE[:CODE.index('static inline')]
        self.assertFalse(re.sub(r'^\s*#.*$', '', prefix, flags=re.M).strip())
        self.assertEqual(CODE[CODE.rindex('}') + 1:].strip(), '#endif')

    def test_invalid_guard_before_reads_or_output_writes(self):
        self.assertIn('if (!ids || !hidden || !kept_indices || !kept_count ||\n'
                      '        count == 0 || count > 32 || capacity < count) return false;', BODY)
        guard_end = BODY.index('return false;')
        for token in ('ids[i]', 'hidden[i]', 'kept_indices[i]', '*kept_count ='):
            self.assertGreater(BODY.index(token), guard_end)

    def test_duplicates_rejected_before_plan_or_commit(self):
        self.assertIn('for (size_t j = 0; j < i; ++j)', BODY)
        duplicate = BODY.index('if (ids[i] == ids[j]) return false;')
        self.assertLess(duplicate, BODY.index('size_t plan[32];'))
        self.assertEqual(BODY.count('return false;'), 2)

    def test_ordered_filter_and_nonempty_fallback(self):
        self.assertIn('for (size_t i = 0; i < count; ++i) {\n'
                      '        if (!hidden[i]) plan[planned_count++] = i;\n    }', BODY)
        self.assertIn('if (planned_count == 0) {', BODY)
        fallback = BODY[BODY.index('if (planned_count == 0) {'):
                        BODY.index('for (size_t i = 0; i < planned_count; ++i)')]
        self.assertIn('size_t fallback = 0;', fallback)
        self.assertIn('if (ids[i] == current_id) {\n'
                      '                fallback = i;\n                break;', fallback)
        self.assertIn('plan[planned_count++] = fallback;', fallback)
        self.assertEqual(BODY.count('current_id'), 1)

    def test_transactional_output_commit_and_untouched_inputs(self):
        commit = BODY.index('kept_indices[i] = plan[i];')
        self.assertLess(BODY.rindex('return false;'), commit)
        self.assertLess(BODY.index('plan[planned_count++] = fallback;'), commit)
        self.assertIn('for (size_t i = 0; i < planned_count; ++i)', BODY)
        self.assertEqual(BODY.count('kept_indices['), 1)
        self.assertEqual(BODY.count('*kept_count = planned_count;'), 1)
        self.assertNotIn('return false;', BODY[commit:])
        self.assertRegex(BODY, r'\*kept_count = planned_count;\s*return true;\s*$')
        self.assertNotRegex(BODY, r'\b(?:ids|hidden)\s*\[[^]]+\]\s*=(?!=)')

    def test_no_allocation_sort_calls_globals_catalog_or_selection(self):
        # Apart from control statements, no calls (including recursive calls).
        calls = set(re.findall(r'\b([A-Za-z_]\w*)\s*\(', BODY))
        self.assertLessEqual(calls, {'if', 'for'})
        self.assertNotRegex(BODY, r'\b(?:static|extern|volatile|goto)\b')
        self.assertNotRegex(CODE, r'@|"|NSUserDefaults|dispatch_|objc_|malloc|qsort')
        self.assertEqual(set(re.findall(r'\b\d+\b', BODY)), {'0', '32'})
        self.assertEqual(re.findall(r'\bsize_t\s+\w+\s*\[\d+\]', BODY),
                         ['size_t plan[32]'])

    def test_comments_explain_storage_ui_selection_and_alias_contract(self):
        for text in ('does NOT change stored hidden IDs',
                     'Future UI must still reject', 'user-initiated hide-all',
                     'leave selection to native code', 'never\n * selects a page',
                     'valid, non-overlapping storage', 'outputs unchanged',
                     'Inputs are never modified'):
            self.assertIn(text, SOURCE)


# Independent executable SPECIFICATION, not a translation/bridge/execution of C.
# Python lists stand in for valid, disjoint C buffers. Sizes/aliasing/lifetimes of
# non-NULL C allocations cannot be inferred or verified by this model.
MODEL_CASES = 0


def specification(ids, hidden, current_id):
    """Filter the complete live order; only an empty result needs fallback."""
    visible = tuple(index for index, is_hidden in enumerate(hidden) if not is_hidden)
    if visible:
        return visible
    return (ids.index(current_id) if current_id in ids else 0,)


def model_call(ids, hidden, count, current_id, output, capacity, output_count):
    """Model API rejection/atomic output; does NOT invoke ks999_homeChannelPlan."""
    global MODEL_CASES
    MODEL_CASES += 1
    if (ids is None or hidden is None or output is None or output_count is None
            or count < 1 or count > 32 or capacity < count):
        return False
    values = tuple(ids[:count])
    if len(set(values)) != count:
        return False
    result = specification(values, tuple(hidden[:count]), current_id)
    output[:len(result)] = result
    output_count[0] = len(result)
    return True


def membership_flags(ids, stored_hidden_ids):
    """Caller-side intersection only; never edits the preference set."""
    return [identifier in stored_hidden_ids for identifier in ids]


class IndependentModel(unittest.TestCase):
    """Assertions describe policy semantics, NOT production C behavior."""

    def check_plan(self, ids, hidden, current_id, expected):
        before_ids, before_hidden = list(ids), list(hidden)
        capacity = len(ids) + 3
        output, output_count = [777] * capacity, [888]
        self.assertTrue(model_call(ids, hidden, len(ids), current_id,
                                   output, capacity, output_count))
        self.assertEqual(output_count, [len(expected)])
        self.assertEqual(output[:len(expected)], list(expected))
        self.assertEqual(output[len(expected):], [777] * (capacity - len(expected)))
        self.assertEqual(ids, before_ids)
        self.assertEqual(hidden, before_hidden)
        self.assertGreaterEqual(output_count[0], 1)
        self.assertEqual(list(expected), sorted(set(expected)))
        return tuple(ids[index] for index in output[:output_count[0]])

    def test_no_hiding_every_supported_size_and_signed_extremes(self):
        for count in range(1, 33):
            ids = [-(2 ** 63)] + [index * -7919 for index in range(1, count)]
            ids[-1] = 2 ** 63 - 1
            self.check_plan(ids, [False] * count, ids[count // 2], range(count))

    def test_current_hidden_does_not_invent_selection_or_keep_it(self):
        self.check_plan([91, -23, 0, 702], [False, True, False, True], -23, (0, 2))

    def test_current_visible_preserves_original_order_not_current_first(self):
        self.check_plan([91, -23, 0, 702], [False, True, False, False], 702, (0, 2, 3))

    def test_missing_current_with_some_visible_still_filters_normally(self):
        self.check_plan([55, 77, 33], [True, False, False], -1, (1, 2))

    def test_all_hidden_current_at_each_index_all_supported_sizes(self):
        for count in range(1, 33):
            ids = [90001 - 31 * index for index in range(count)]
            for current_index, current in enumerate(ids):
                self.check_plan(ids, [True] * count, current, (current_index,))

    def test_all_hidden_missing_current_uses_source_first_not_minimum(self):
        self.check_plan([987, -400, 0, 6], [True] * 4, 12, (0,))
        self.check_plan([2 ** 63 - 1, -(2 ** 63)], [True, True], 0, (0,))

    def test_singleton_hidden_or_visible_present_or_missing_current(self):
        for hidden in (False, True):
            for current in (-1, 0):
                self.check_plan([-1], [hidden], current, (0,))

    def test_dynamic_add_disappear_reappear_and_reorder_no_storage_writes(self):
        stored = {34, 987654321}
        before = stored.copy()
        snapshots = (
            ([11, 34, 56], (0, 2)),
            ([78, 56, 34, 11], (0, 1, 3)),
            ([78, 56, 11], (0, 1, 2)),
            ([34, 11, 90, 56, 78], (1, 2, 3, 4)),
            ([56, 34, 11, 90, 78], (0, 2, 3, 4)),
        )
        for ids, expected in snapshots:
            self.check_plan(ids, membership_flags(ids, stored), 56, expected)
            self.assertEqual(stored, before)

    def test_unknown_hidden_ids_intersect_only_and_apply_if_they_appear(self):
        stored = {-300, 999, 3000}
        before = stored.copy()
        self.check_plan([66, 77], membership_flags([66, 77], stored), 66, (0, 1))
        ids = [999, 77, 3000, 66, -300]
        self.check_plan(ids, membership_flags(ids, stored), 77, (1, 3))
        self.assertEqual(stored, before)

    def test_native_shrink_to_all_hidden_fallback_does_not_clear_storage(self):
        stored = {18, 27}
        self.check_plan([18, 27, 45], membership_flags([18, 27, 45], stored), 27, (2,))
        self.check_plan([18, 27], membership_flags([18, 27], stored), 27, (1,))
        self.check_plan([18], membership_flags([18], stored), 27, (0,))
        self.check_plan([27, 45, 18], membership_flags([27, 45, 18], stored), 27, (1,))
        self.assertEqual(stored, {18, 27})

    def test_exhaustive_permutations_masks_and_present_or_missing_current(self):
        ids_domain = (-(2 ** 63), 0, 203, 2 ** 63 - 1)
        for order in permutations(ids_domain):
            ids = list(order)
            for mask in range(1 << len(ids)):
                hidden = [bool(mask & (1 << i)) for i in range(len(ids))]
                visible = tuple(i for i in range(len(ids)) if not hidden[i])
                for current in ids + [404]:
                    expected = visible or (ids.index(current) if current in ids else 0,)
                    self.check_plan(ids, hidden, current, expected)

    def test_exact_capacity_succeeds_and_output_tail_untouched(self):
        output, count = [111, 222, 333], [444]
        self.assertTrue(model_call([3, 8, 1], [True, False, True], 3, 8,
                                   output, 3, count))
        self.assertEqual(output, [1, 222, 333])
        self.assertEqual(count, [1])

    def assert_rejected_unchanged(self, ids, hidden, count, current, capacity,
                                  null_output=False, null_count=False):
        output = None if null_output else [111] * 36
        output_count = None if null_count else [222]
        original_ids = None if ids is None else list(ids)
        original_hidden = None if hidden is None else list(hidden)
        original_output = None if output is None else list(output)
        original_count = None if output_count is None else list(output_count)
        self.assertFalse(model_call(ids, hidden, count, current,
                                    output, capacity, output_count))
        self.assertEqual(ids, original_ids)
        self.assertEqual(hidden, original_hidden)
        self.assertEqual(output, original_output)
        self.assertEqual(output_count, original_count)

    def test_null_each_pointer_rejects_without_output_pollution(self):
        self.assert_rejected_unchanged(None, [False], 1, 7, 36)
        self.assert_rejected_unchanged([7], None, 1, 7, 36)
        self.assert_rejected_unchanged([7], [False], 1, 7, 36, null_output=True)
        self.assert_rejected_unchanged([7], [False], 1, 7, 36, null_count=True)

    def test_invalid_count_and_undersized_capacity_do_not_pollute(self):
        self.assert_rejected_unchanged([], [], 0, 7, 36)
        self.assert_rejected_unchanged(list(range(33)), [False] * 33, 33, 7, 36)
        for count in range(1, 33):
            for capacity in range(count):
                self.assert_rejected_unchanged(list(range(count)), [True] * count,
                                               count, 0, capacity)

    def test_duplicate_any_pair_even_if_hidden_does_not_pollute(self):
        for left in range(32):
            for right in range(left + 1, 32):
                ids = list(range(32))
                ids[right] = ids[left]
                self.assert_rejected_unchanged(ids, [True] * 32, 32, ids[left], 36)
        self.assert_rejected_unchanged([9, 2, 9], [False] * 3, 3, 9, 36)

    def test_failure_after_success_preserves_existing_plan(self):
        output, count = [111] * 4, [222]
        self.assertTrue(model_call([9, 5, 2], [False, True, False], 3, 5,
                                   output, 4, count))
        before_output, before_count = list(output), list(count)
        self.assertFalse(model_call([9, 2, 9], [False] * 3, 3, 9, output, 4, count))
        self.assertEqual(output, before_output)
        self.assertEqual(count, before_count)


if __name__ == '__main__':
    print('LAYER: source text contracts + independent Python model; C NOT EXECUTED',
          flush=True)
    suite = unittest.TestSuite()
    loader = unittest.defaultTestLoader
    contracts = loader.loadTestsFromTestCase(SourceContract)
    models = loader.loadTestsFromTestCase(IndependentModel)
    contract_count, model_count = contracts.countTestCases(), models.countTestCases()
    suite.addTests(contracts)
    suite.addTests(models)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    print(f'COUNTS: source_contract_tests={contract_count}; model_tests={model_count}; '
          f'model_calls={MODEL_CASES}; failures={len(result.failures)}; '
          f'errors={len(result.errors)}; C_executions=0', flush=True)
    raise SystemExit(0 if result.wasSuccessful() else 1)
