"""Parser regressions and mutation checks against the real UI uniqueness contract.

Run: python3 -B Tests/check-hook-selector-parser.py [-q]
Only temporary fixture trees are written; repository Hooks are never modified.
"""
import importlib.util
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

from hook_selector_parser import parse_hook_selectors


class HookSelectorParserTests(unittest.TestCase):
    def test_multiline_selector_with_comments_and_blank_lines(self):
        source = '''
            %hook Example
            - (void)updateWithFeed:(id)feed loopCount:(long long)loopCount

                // The remaining labels must not be truncated.
                playTime:(double)playTime /* ignored: */
                totalDuration:(double)totalDuration
            { %orig; }
            %end
        '''
        self.assertEqual(parse_hook_selectors(source), [
            ('Example', 'updateWithFeed:loopCount:playTime:totalDuration:'),
        ])

    def test_single_line_signature_does_not_consume_body_selectors(self):
        self.assertEqual(parse_hook_selectors('''
            %hook Example
            - (id)first:(id)a second:(id)b { return [a unrelated:b]; }
            %end
        '''), [('Example', 'first:second:')])

    def test_no_argument_instance_and_class_methods(self):
        self.assertEqual(parse_hook_selectors('''
            %hook Example
            - (void)viewDidLoad { %orig; }
            + (id)sharedInstance { return nil; }
            %end
        '''), [('Example', 'viewDidLoad'), ('Example', 'sharedInstance')])

    def test_signature_whitespace_is_not_line_sensitive(self):
        self.assertEqual(parse_hook_selectors('''
            %hook /* name */ Example
            - /* kind */ (void)
                first /* label */ : (id)value
                second\t:\t(long long)count { %orig; }
            %end
        '''), [('Example', 'first:second:')])

    def test_comments_cannot_create_methods_or_end_scopes(self):
        self.assertEqual(parse_hook_selectors('''
            // %hook Fake
            // - (void)fake {}
            /* %hook Fake - (void)fake {} %end */
            %hook Example
            /* %end\n- (void)notAMethod {} */
            - (void)real { %orig; } // ignored: %end
            %end
        '''), [('Example', 'real')])

    def test_nested_types_do_not_supply_selector_labels(self):
        self.assertEqual(parse_hook_selectors('''
            %hook Example
            - (void (^)(id))callbackFor:(id)feed
                completion:(void (^)(id, SEL))completion
                other:(id __attribute__((annotate("not:a:label:"))))other {}
            %end
        '''), [('Example', 'callbackFor:completion:other:')])

    def test_method_body_strings_chars_and_nested_blocks_are_ignored(self):
        source = r'''
            %hook Example
            - (void)first {
                id text = @"quote: \" %end - (void)fake {";
                char brace = '}';
                char quote = '\'';
                void (^block)(void) = ^{ if (YES) { %orig; } };
                // } %end
                /* { %hook Fake */
            }
            - (void)second {}
            %end
        '''
        self.assertEqual(parse_hook_selectors(source), [
            ('Example', 'first'), ('Example', 'second'),
        ])

    def test_group_and_hook_scope_exclude_other_objective_c_methods(self):
        self.assertEqual(parse_hook_selectors('''
            @implementation Outside
            - (void)outside {}
            @end
            %group Feature
            %hook First
            - (void)layoutSubviews {}
            %end
            - (void)betweenHooks {}
            %hook Second
            - (void)layoutSubviews {}
            %end
            %end
            - (void)afterGroup {}
            %hook Third
            + (void)standalone {}
            %end
        '''), [('First', 'layoutSubviews'), ('Second', 'layoutSubviews'),
              ('Third', 'standalone')])

    def test_same_prefix_with_different_full_selectors_is_not_duplicate(self):
        self.assertEqual(parse_hook_selectors('''
            %hook Example
            - (void)feed:(id)feed count:(id)count playTime:(double)time {}
            - (void)feed:(id)feed count:(id)count totalDuration:(double)duration {}
            %end
        '''), [('Example', 'feed:count:playTime:'),
              ('Example', 'feed:count:totalDuration:')])

    def test_duplicate_selectors_preserve_multiplicity_across_hook_blocks(self):
        pair = ('Example', 'feed:count:')
        actual = parse_hook_selectors('''
            %hook Example
            - (void)feed:(id)feed count:(long long)count {}
            %end
            %hook Example
            - (void)feed:(id)other
                /* same selector */ count:(long long)otherCount {}
            %end
        ''')
        self.assertEqual(actual, [pair, pair])
        with self.assertRaises(AssertionError):
            self.assertCountEqual(actual, {pair})

    def test_class_instance_collision_preserves_legacy_pair_key(self):
        pair = ('Example', 'sharedSelector')
        actual = parse_hook_selectors('''
            %hook Example
            + (id)sharedSelector { return nil; }
            - (id)sharedSelector { return nil; }
            %end
        ''')
        self.assertEqual(actual, [pair, pair])
        with self.assertRaises(AssertionError):
            self.assertCountEqual(actual, {pair})

    def test_unterminated_or_mismatched_source_fails_explicitly(self):
        for source in (
            '%hook Example - (void)partial:(id)value',
            '%hook Example - (void)partial:(id)value %end',
            '%hook Example - (void)broken { ] } %end',
            '%hook Example - (void)valid {}',
            '%end',
        ):
            with self.subTest(source=source), self.assertRaises(ValueError):
                parse_hook_selectors(source)


class HookSelectorContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        path = Path(__file__).with_name('check-ui-contract.py')
        spec = importlib.util.spec_from_file_location('ks999_ui_contract', path)
        cls.contract = importlib.util.module_from_spec(spec)
        # The UI script accepts an optional source-root positional argument.
        # Do not let this test runner's unittest arguments change that root.
        with patch.object(sys, 'argv', [str(path)]):
            spec.loader.exec_module(cls.contract)

    def _check_real_contract(self, extra_source=None):
        contract = self.contract.UIContracts('test_unique_scoped_hooks')
        if extra_source is None:
            contract.test_unique_scoped_hooks()
            return
        # Copy only source text into a disposable tree: also exercise the real
        # '*.xm' discovery path, not a mocked parser or a hardcoded file list.
        with tempfile.TemporaryDirectory(prefix='ks999-hook-contract-') as temp:
            root = Path(temp)
            hooks = root / 'Hooks'
            hooks.mkdir()
            for path in (self.contract.P / 'Hooks').glob('*.xm'):
                (hooks / path.name).write_text(path.read_text())
            (hooks / 'KS999FutureContractFixture.xm').write_text(extra_source)
            with patch.object(self.contract, 'P', root):
                contract.test_unique_scoped_hooks()

    def test_current_production_inventory_matches_explicit_expected(self):
        self._check_real_contract()

    def test_unregistered_selector_in_new_hook_file_fails_real_contract(self):
        with self.assertRaisesRegex(AssertionError, 'ks999_unregisteredFutureSelector:'):
            self._check_real_contract('''
                %hook KS999KwaiAutoSwitchNextModule
                - (void)ks999_unregisteredFutureSelector:(id)value {}
                %end
            ''')

    def test_unregistered_class_in_new_hook_file_fails_real_contract(self):
        with self.assertRaisesRegex(AssertionError, 'KS999UnregisteredFutureHook'):
            self._check_real_contract('''
                %hook KS999UnregisteredFutureHook
                - (void)viewDidLoad {}
                %end
            ''')

    def test_duplicate_multiline_selector_in_new_file_fails_real_contract(self):
        with self.assertRaisesRegex(AssertionError, 'First has 2, Second has 1'):
            self._check_real_contract('''
                %hook KS999KwaiAutoSwitchNextModule
                - (void)updateWithFeed:(id)feed
                    loopCount:(long long)count /* preserve duplicate counts */

                    playTime:(double)time totalDuration:(double)duration {}
                %end
            ''')

    def test_class_instance_collision_in_new_file_fails_real_contract(self):
        with self.assertRaisesRegex(AssertionError, 'First has 2, Second has 1'):
            self._check_real_contract('''
                %hook KS999KwaiStartupMuteManager
                + (id)init { return nil; }
                %end
            ''')


if __name__ == '__main__':
    unittest.main(verbosity=2)
