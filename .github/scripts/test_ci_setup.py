#!/usr/bin/env python3
"""CI-only regression tests: stdlib, fake commands, never install or fetch packages."""
import copy
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile
import unittest
from unittest import mock

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent


def load(name, filename):
    spec = importlib.util.spec_from_file_location(name, HERE / filename)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


deps = load('ci_dependencies', 'prepare-ci-dependencies.py')
sdk = load('ci_sdk', 'prepare-ci-sdk.py')


def formula(name, requires=()):
    return {'name': name, 'full_name': name, 'dependencies': list(requires),
            'recommended_dependencies': [], 'optional_dependencies': [],
            'build_dependencies': [], 'uses_from_macos': [], 'uses_from_macos_bounds': [],
            'requirements': [], 'versions': {'stable': '1.0'}, 'variations': {},
            'installed': [], 'options': [], 'pour_bottle_only_if': None,
            'bottle': {'stable': {'files': {'arm64_sequoia': {
                'cellar': ':any', 'sha256': 'a' * 64, 'url': 'https://example.invalid/bottle'}}}}}


class Dependencies(unittest.TestCase):
    def setUp(self):
        self.calls = []
        self.present = {'ldid', 'dpkg', 'xz'}
        self.info = {'ldid': formula('ldid', ['crypto']), 'crypto': formula('crypto', ['base']),
                     'base': formula('base'), 'dpkg': formula('dpkg'), 'xz': formula('xz')}
        self.fail = None
        self.system = 'Darwin'
        self.arch = 'arm64'
        self.prefix = '/opt/homebrew'
        self.runtime = 'dyld[123]: <fixture> /usr/lib/libSystem.B.dylib\n'
        self.tool_arch = 'Mach-O 64-bit executable arm64'
        def which(name):
            if name == 'brew':
                return '/opt/homebrew/bin/brew'
            root = {'dpkg-deb': 'dpkg'}.get(name, name)
            isolated = f'/opt/homebrew/opt/{root}/bin'
            if root in self.present:
                return f'{isolated}/{name}' if isolated in deps.ENV.get('PATH', '').split(':') else f'/opt/homebrew/bin/{name}'
            return None
        self.enterContext(mock.patch.object(deps.shutil, 'which', side_effect=which))
        self.enterContext(mock.patch.object(deps.subprocess, 'run', side_effect=self.fake))
        self.enterContext(mock.patch.dict(deps.ENV, {'PATH': '/opt/homebrew/bin'}, clear=True))
        self.enterContext(mock.patch.dict(os.environ, {'PATH': '/opt/homebrew/bin'}))

    def fake(self, command, **kwargs):
        self.calls.append(command)
        args = command[1:]
        code, out, err = 0, '', ''
        if command[0] == 'uname':
            out = self.system if args == ['-s'] else self.arch
        elif command[0] == 'sw_vers':
            out = '15.7'
        elif command[0] == '/usr/bin/file':
            out = self.tool_arch
        elif command[0].endswith('/brew'):
            if args[:1] == ['--prefix']:
                out = self.prefix if len(args) == 1 else self.prefix + '/opt/' + args[-1]
            elif args == ['--cellar']:
                out = self.prefix + '/Cellar'
            elif args == ['--version']:
                out = 'Homebrew fake 7.0.17'
            elif args[:2] == ['list', '--versions']:
                code = 1
            elif args[0] == 'info':
                out = json.dumps({'formulae': [self.info[args[-1]]]})
            elif args[0] in ('fetch', 'install'):
                if self.fail == (args[0], args[-1]):
                    code, err = 1, 'simulated brew failure'
                elif args[0] == 'install':
                    self.present.add(args[-1])
            else:
                raise AssertionError(command)
        else:
            out = 'Usage: ldid -S' if command[0].endswith('/ldid') else 'tool version 1'
            self.assertEqual('1', kwargs['env'].get('DYLD_PRINT_LIBRARIES'))
            err = self.runtime
        return subprocess.CompletedProcess(command, code, out, err)

    def installs(self):
        return [c for c in self.calls if c[1:2] == ['install']]

    def test_unrelated_old_openssl_does_not_block_usable_tools(self):
        with tempfile.TemporaryDirectory() as temp:
            old = Path(temp) / 'openssl'
            old.symlink_to('/opt/homebrew/opt/openssl@1.1/bin/openssl')
            with mock.patch.dict(deps.ENV, {'PATH': temp}):
                deps.main()
            self.assertEqual('/opt/homebrew/opt/openssl@1.1/bin/openssl', os.readlink(old))
            self.assertEqual([], self.installs())
            self.assertFalse(any(c[1:2] in (['link'], ['unlink']) for c in self.calls))

    def test_reuse_self_checked_tools_without_install_or_metadata(self):
        deps.main()
        self.assertEqual([], self.installs())
        self.assertFalse(any(c[1:2] == ['info'] for c in self.calls))

    def test_topological_each_node_explicit_force_bottle(self):
        self.present.remove('ldid')
        deps.main()
        expected = ['base', 'crypto', 'ldid']
        for verb in ('fetch', 'install'):
            commands = [c for c in self.calls if c[1:2] == [verb]]
            self.assertEqual(expected, [c[-1] for c in commands])
            self.assertTrue(all(c[2:4] == ['--force-bottle', '--formula'] for c in commands))
        last_info = max(i for i,c in enumerate(self.calls) if c[1:2] == ['info'])
        first_fetch = min(i for i,c in enumerate(self.calls) if c[1:2] == ['fetch'])
        self.assertLess(last_info, first_fetch)

    def test_dependency_no_bottle_wrong_arch_cellar_missing_fields_rejected(self):
        original = copy.deepcopy(self.info['base'])
        for kind in ('missing', 'arch', 'cellar', 'field', 'invalid-json', 'unknown-bounds'):
            with self.subTest(kind=kind):
                self.info['base'] = copy.deepcopy(original)
                entry = self.info['base']
                if kind == 'missing':
                    entry['bottle']['stable']['files'] = {}
                elif kind == 'arch':
                    entry['bottle']['stable']['files']['x86_64_sequoia'] = entry['bottle']['stable']['files'].pop('arm64_sequoia')
                elif kind == 'cellar':
                    entry['bottle']['stable']['files']['arm64_sequoia']['cellar'] = '/usr/local/Cellar'
                elif kind == 'field':
                    del entry['dependencies']
                elif kind == 'invalid-json':
                    entry['versions'] = None
                else:
                    entry['uses_from_macos'] = ['zlib']
                self.present.discard('ldid')
                self.calls.clear()
                with self.assertRaises(deps.SetupError):
                    deps.main()
                self.assertFalse(any(c[1:2] in (['fetch'], ['install']) for c in self.calls))

    def test_all_bottle_accepted(self):
        files = self.info['base']['bottle']['stable']['files']
        files['all'] = files.pop('arm64_sequoia')
        self.assertEqual(['base', 'crypto', 'ldid'], deps.plan('/opt/homebrew/bin/brew', ['ldid']))

    def test_brew_failure_stops_without_next_install(self):
        for verb in ('fetch', 'install'):
            with self.subTest(verb=verb):
                self.calls.clear()
                self.present.discard('ldid')
                self.fail = (verb, 'base')
                with self.assertRaises(deps.SetupError):
                    deps.main()
                self.assertFalse(any(c[1:2] == ['install'] and c[-1] in ('crypto', 'ldid') for c in self.calls))

    def test_wrong_host_and_prefix_fail_before_install(self):
        for system, arch, prefix in [('Linux', 'arm64', '/opt/homebrew'),
                                     ('Darwin', 'x86_64', '/opt/homebrew'),
                                     ('Darwin', 'arm64', '/usr/local')]:
            with self.subTest(system=system, arch=arch, prefix=prefix):
                self.system, self.arch, self.prefix = system, arch, prefix
                with self.assertRaises(deps.SetupError):
                    deps.main()
                self.assertEqual([], self.installs())

    def test_native_brew_symlink_allowed_intel_target_rejected(self):
        real_resolve = Path.resolve
        with mock.patch.object(Path, 'resolve', autospec=True,
                               side_effect=lambda path: Path('/opt/homebrew/Homebrew/bin/brew')
                               if str(path) == '/opt/homebrew/bin/brew' else real_resolve(path)):
            self.assertEqual('/opt/homebrew/bin/brew', deps.host())
        with mock.patch.object(Path, 'resolve', return_value=Path('/usr/local/Homebrew/bin/brew')):
            with self.assertRaises(deps.SetupError):
                deps.host()

    def test_homebrew_v2_without_variations_uses_formula_defaults(self):
        original = copy.deepcopy(self.info['ldid'])
        self.info['ldid']['dependencies'] = ['crypto']
        for mode in ('missing', 'null', 'empty', 'other-platform'):
            with self.subTest(mode=mode):
                self.info['ldid'] = copy.deepcopy(original)
                self.info['ldid']['dependencies'] = ['crypto']
                if mode == 'missing':
                    self.info['ldid'].pop('variations')
                elif mode == 'null':
                    self.info['ldid']['variations'] = None
                elif mode == 'empty':
                    self.info['ldid']['variations'] = {}
                else:
                    self.info['ldid']['variations'] = {
                        'arm64_tahoe': {'dependencies': ['wrong-platform-only']}}
                self.assertEqual(['base', 'crypto', 'ldid'],
                                 deps.plan('/opt/homebrew/bin/brew', ['ldid']))
    def test_malformed_variations_still_fail_closed(self):
        self.info['ldid']['variations'] = ['not-a-platform-map']
        with self.assertRaises(deps.SetupError):
            deps.plan('/opt/homebrew/bin/brew', ['ldid'])

    def test_actual_host_variations_override_default_dependencies(self):
        self.info['ldid']['dependencies'] = ['not-on-native-host']
        self.info['ldid']['variations'] = {'arm64_sequoia': {'dependencies': ['crypto']}}
        self.assertEqual(['base', 'crypto', 'ldid'], deps.plan('/opt/homebrew/bin/brew', ['ldid']))

    def test_unknown_installed_options_and_conditional_bottles_rejected(self):
        for key, value in [('installed', [{'used_options': ['--with-extra']}]),
                           ('pour_bottle_only_if', 'clt_installed')]:
            with self.subTest(key=key):
                self.info['base'][key] = value
                with self.assertRaises(deps.SetupError):
                    deps.plan('/opt/homebrew/bin/brew', ['ldid'])
                self.info['base'] = formula('base')

    def test_cross_arch_actual_tool_rejected(self):
        self.tool_arch = 'Mach-O 64-bit executable x86_64'
        self.assertFalse(deps.usable('ldid'))

    def test_formula_prefix_outside_native_root_rejected(self):
        self.prefix = '/usr/local'
        with self.assertRaises(deps.SetupError):
            deps.formula_bin('/opt/homebrew/bin/brew', 'ldid')

    def test_actual_old_runtime_missing_library_or_unobservable_load_fails(self):
        for runtime in ('dyld[123]: <fixture> /opt/homebrew/opt/openssl@1.1/lib/libcrypto.1.1.dylib\n',
                        'Library not loaded: missing.dylib', ''):
            with self.subTest(runtime=runtime):
                self.runtime = runtime
                with self.assertRaises(deps.SetupError):
                    deps.main()
                self.assertEqual([], self.installs())

    def test_missing_tools_skip_link_isolated_path_and_old_link_untouched(self):
        self.present.remove('ldid')
        self.info['crypto']['dependencies'].append('openssl@3')
        self.info['openssl@3'] = formula('openssl@3')
        with tempfile.TemporaryDirectory() as temp:
            old = Path(temp) / 'openssl'
            old.symlink_to('/opt/homebrew/opt/openssl@1.1/bin/openssl')
            github_path = Path(temp) / 'github-path'
            with mock.patch.dict(deps.ENV, {'PATH': temp}), mock.patch.dict(os.environ, {'GITHUB_PATH': str(github_path)}):
                deps.main()
                effective = deps.ENV['PATH'].split(':')
            expected = ['/opt/homebrew/opt/openssl@3/bin', '/opt/homebrew/opt/ldid/bin']
            self.assertEqual(expected, effective[:2])
            propagated = list(reversed(github_path.read_text().splitlines()))
            self.assertEqual(expected, propagated[:2])
            self.assertEqual('/opt/homebrew/opt/openssl@1.1/bin/openssl', os.readlink(old))
            self.assertTrue(all('--skip-link' in c for c in self.installs()))
            self.assertFalse(any(c[1:2] in (['link'], ['unlink']) for c in self.calls))
            self.assertTrue(any(c[0] == '/opt/homebrew/opt/ldid/bin/ldid' for c in self.calls))


class DpkgWrapper(unittest.TestCase):
    def setUp(self):
        self.base = Path(self.enterContext(tempfile.TemporaryDirectory())).resolve() / 'opt/homebrew'
        self.keg = self.base / 'Cellar/dpkg/1.23.12'
        self.wrapper = self.keg / 'bin/dpkg-deb'
        self.target = self.keg / 'libexec/bin/dpkg-deb'
        self.perl = self.keg / 'libexec/lib/perl5'
        self.wrapper.parent.mkdir(parents=True)
        self.target.parent.mkdir(parents=True)
        self.perl.mkdir(parents=True)
        self.target.write_bytes(b'fixture Mach-O placeholder, not executed')
        (self.base / 'opt').mkdir()
        (self.base / 'opt/dpkg').symlink_to(self.keg, target_is_directory=True)
        self.entry = self.base / 'opt/dpkg/bin/dpkg-deb'
        self.write_wrapper()
        self.calls = []
        self.target_arch = 'Mach-O 64-bit executable arm64'
        self.runtime = 'dyld[123]: <fixture> /usr/lib/libSystem.B.dylib\n'
        self.wrapper_status = 0
        self.enterContext(mock.patch.object(deps, 'PREFIX', self.base))
        self.enterContext(mock.patch.object(deps.shutil, 'which', return_value=str(self.entry)))
        self.enterContext(mock.patch.object(deps.subprocess, 'run', side_effect=self.fake))

    def write_wrapper(self, target=None, perl=None, suffix=''):
        self.wrapper.write_text(f'#!/bin/bash\nPERL5LIB="{perl or self.perl}" exec "{target or self.target}"  "$@"\n' + suffix)

    def fake(self, command, **kwargs):
        self.calls.append(command)
        if command[0] == '/usr/bin/file':
            out = ('Bourne-Again shell script text executable, ASCII text'
                   if Path(command[-1]).resolve() == self.wrapper else self.target_arch)
            return subprocess.CompletedProcess(command, 0, out, '')
        self.assertEqual(['--version'], command[1:])
        self.assertEqual('1', kwargs['env'].get('DYLD_PRINT_LIBRARIES'))
        code = self.wrapper_status if command[0] == str(self.entry) else 0
        return subprocess.CompletedProcess(command, code, 'Debian dpkg-deb version 1.23.12 (arm64)\n', self.runtime)

    def test_official_two_line_wrapper_validates_native_target_and_entry(self):
        self.assertTrue(deps.usable('dpkg'))
        self.assertTrue(any(c[0] == str(self.target) for c in self.calls))
        self.assertTrue(any(c[0] == str(self.entry) for c in self.calls))

    def test_wrapper_extra_commands_or_environment_rejected_before_execute(self):
        for body in (self.wrapper.read_text() + 'echo unexpected\n',
                     self.wrapper.read_text().replace('PERL5LIB=', 'EVIL=')):
            with self.subTest(body=body):
                self.wrapper.write_text(body)
                self.calls.clear()
                with self.assertRaises(deps.SetupError):
                    deps.usable('dpkg')
                self.assertFalse(any(c[0] in (str(self.entry), str(self.target)) for c in self.calls))

    def test_wrapper_cross_keg_target_and_perl_path_rejected(self):
        foreign = self.base / 'Cellar/dpkg/other/libexec'
        (foreign / 'bin').mkdir(parents=True)
        (foreign / 'lib/perl5').mkdir(parents=True)
        (foreign / 'bin/dpkg-deb').write_bytes(b'not executed')
        for target, perl in ((foreign / 'bin/dpkg-deb', self.perl),
                             (self.target, foreign / 'lib/perl5')):
            with self.subTest(target=target, perl=perl):
                self.write_wrapper(target=target, perl=perl)
                with self.assertRaises(deps.SetupError):
                    deps.usable('dpkg')

    def test_wrapper_symlink_escape_rejected(self):
        outside = self.base / 'outside'
        outside.write_bytes(b'not executed')
        self.target.unlink()
        self.target.symlink_to(outside)
        with self.assertRaises(deps.SetupError):
            deps.usable('dpkg')

    def test_wrapper_real_target_intel_rejected(self):
        self.target_arch = 'Mach-O 64-bit executable x86_64'
        with self.assertRaises(deps.SetupError):
            deps.usable('dpkg')
        self.assertFalse(any(c[0] == str(self.target) for c in self.calls))

    def test_wrapper_real_target_old_runtime_missing_or_unobservable_rejected(self):
        for runtime in ('dyld[123]: <fixture> /opt/homebrew/opt/openssl@1.1/lib/libcrypto.1.1.dylib\n',
                        'Library not loaded: missing.dylib', ''):
            with self.subTest(runtime=runtime):
                self.runtime = runtime
                with self.assertRaises(deps.SetupError):
                    deps.usable('dpkg')

    def test_wrapper_entry_must_itself_execute_successfully(self):
        self.wrapper_status = 1
        with self.assertRaisesRegex(deps.SetupError, 'wrapper version check failed'):
            deps.usable('dpkg')

    def test_wrapper_exception_is_not_a_generic_script_allowance(self):
        self.assertFalse(deps.usable('ldid'))
        self.assertFalse(any(c[0] == str(self.target) for c in self.calls))


class SDKCache(unittest.TestCase):
    def setUp(self):
        self.temp = self.enterContext(tempfile.TemporaryDirectory())
        self.base = Path(self.temp)
        self.source = self.base / 'fixture' / sdk.SDK
        (self.source / 'usr/include').mkdir(parents=True)
        (self.source / 'usr/include/test.h').write_text('/* fixture */\n')
        (self.source / 'usr/current').symlink_to('include')
        (self.source / 'SDKSettings.plist').write_bytes(plistlib.dumps({
            'Version': '16.4', 'CanonicalName': 'iphoneos16.4'}))
        self.tree = sdk.inventory(self.source)[1]
        self.enterContext(mock.patch.object(sdk, 'TREE', self.tree))
        self.cache = self.base / 'cache'
        self.theos = self.base / 'theos'
        self.calls = []

    def seed(self):
        sdk.shutil.copytree(self.source, self.cache / sdk.SDK, symlinks=True)
        (self.cache / sdk.MANIFEST).write_text(json.dumps(sdk.manifest_for(self.cache / sdk.SDK)))

    def fake_git(self, command, **kwargs):
        self.calls.append(command)
        args = command[1:]
        out = ''
        if args[0] == 'init':
            Path(args[1]).mkdir()
        elif 'checkout' in args:
            sdk.shutil.copytree(self.source, Path(args[1]) / sdk.SDK, symlinks=True)
        elif 'rev-parse' in args:
            out = sdk.REVISION if args[-1] == 'HEAD' else self.tree
        return subprocess.CompletedProcess(command, 0, out, '')

    def test_miss_fetches_only_pinned_revision_sparse_path(self):
        with mock.patch.object(sdk.subprocess, 'run', side_effect=self.fake_git):
            sdk.prepare(self.cache, self.theos, False)
        self.assertTrue(any(c[-1] == sdk.REVISION and 'fetch' in c for c in self.calls))
        self.assertTrue(any('sparse-checkout' in c and c[-1] == sdk.SDK for c in self.calls))
        self.assertFalse(any('master' in c or 'main' in c for c in self.calls))
        self.assertTrue((self.theos / 'sdks' / sdk.SDK / 'usr/current').is_symlink())
        self.assertEqual(sdk.validate(self.cache), sdk.manifest_for(self.theos / 'sdks' / sdk.SDK))

    def test_exact_cache_hit_never_network_and_source_unchanged(self):
        self.seed()
        before = sdk.inventory(self.source)
        with mock.patch.object(sdk.subprocess, 'run', side_effect=AssertionError('network on hit')):
            sdk.prepare(self.cache, self.theos, True)
        self.assertEqual(before, sdk.inventory(self.source))
        self.assertFalse((self.theos / 'sdks' / sdk.SDK / sdk.MANIFEST).exists())

    def test_corrupt_file_rejected_no_network(self):
        self.seed()
        (self.cache / sdk.SDK / 'usr/include/test.h').write_text('tampered')
        with mock.patch.object(sdk.subprocess, 'run', side_effect=AssertionError('network')):
            with self.assertRaises(sdk.SetupError):
                sdk.prepare(self.cache, self.theos, True)
        self.assertFalse(self.theos.exists())

    def test_manifest_path_and_identity_tamper_rejected(self):
        self.seed()
        path = self.cache / sdk.MANIFEST
        original = path.read_text()
        for name in ('../escape', '/absolute', 'usr/../escape', 'a//b'):
            with self.subTest(name=name):
                data = json.loads(original)
                data['entries'][name] = {'type': 'file', 'sha256': '0' * 64}
                path.write_text(json.dumps(data))
                with self.assertRaises(sdk.SetupError):
                    sdk.validate(self.cache)
        data = json.loads(original)
        data['revision'] = 'master'
        path.write_text(json.dumps(data))
        with self.assertRaises(sdk.SetupError):
            sdk.validate(self.cache)

    def test_symlink_tamper_absolute_escape_and_internal_rejected(self):
        self.seed()
        path = self.cache / sdk.SDK / 'usr/current'
        for target in ('/etc/passwd', '../../../escape', 'include/test.h'):
            with self.subTest(target=target):
                path.unlink()
                path.symlink_to(target)
                with self.assertRaises(sdk.SetupError):
                    sdk.validate(self.cache)

    def test_missing_and_extra_files_rejected(self):
        self.seed()
        extra = self.cache / sdk.SDK / 'unexpected'
        extra.write_text('not in upstream')
        with self.assertRaises(sdk.SetupError):
            sdk.validate(self.cache)
        extra.unlink()
        (self.cache / sdk.SDK / 'usr/include/test.h').unlink()
        with self.assertRaises(sdk.SetupError):
            sdk.validate(self.cache)

    def test_metadata_mismatch_and_manifest_symlink_rejected(self):
        self.seed()
        path = self.cache / sdk.MANIFEST
        raw = path.read_text()
        path.unlink()
        outside = self.base / 'manifest'
        outside.write_text(raw)
        path.symlink_to(outside)
        with self.assertRaises(sdk.SetupError):
            sdk.validate(self.cache)
        path.unlink()
        path.write_text(raw)
        (self.cache / sdk.SDK / 'SDKSettings.plist').write_bytes(plistlib.dumps({'Version': '17.0'}))
        with self.assertRaises(sdk.SetupError):
            sdk.validate(self.cache)

    def test_git_tree_hash_matches_real_git(self):
        # Local Git plumbing only: no clone, network, macOS emulation or package install.
        git_root = self.source.parent
        subprocess.run(['git', 'init', '-q', str(git_root)], check=True)
        subprocess.run(['git', '-C', str(git_root), 'add', sdk.SDK], check=True)
        tree = subprocess.check_output(['git', '-C', str(git_root), 'write-tree'], text=True).strip()
        actual = subprocess.check_output(['git', '-C', str(git_root), 'ls-tree', tree, sdk.SDK], text=True)
        self.assertEqual(self.tree, actual.split()[2])


class IntelTools(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.env = self.root / 'env'
        self.path = self.root / 'path'
        self.enterContext(mock.patch.dict(os.environ, {'RUNNER_TEMP': str(self.root),
            'GITHUB_PATH': str(self.path), 'GITHUB_ENV': str(self.env)}))
        self.blob = b'fixture only'
        self.enterContext(mock.patch.object(deps, 'INTEL_SHA256', deps.hashlib.sha256(self.blob).hexdigest()))
        self.enterContext(mock.patch.object(deps.os, 'access', return_value=True))
        self.enterContext(mock.patch.object(deps, 'run', side_effect=self.command))
        self.executed = False
        self.machine = 'x86_64'
        self.archs = 'x86_64'

    def command(self, args, **kwargs):
        cmd = list(map(str, args))
        output, err = '', ''
        if cmd == ['uname', '-s']:
            output = 'Darwin'
        elif cmd == ['uname', '-m']:
            output = self.machine
        elif cmd == ['sw_vers', '-productVersion']:
            output = '15.8'
        elif cmd[0] == '/usr/bin/curl':
            self.assertEqual(cmd[-1], deps.INTEL_LDID)
            self.assertIn('--proto-redir', cmd)
            Path(cmd[-2]).write_bytes(self.blob)
        elif cmd[:3] == ['xcrun', 'lipo', '-archs']:
            output = self.archs
        elif cmd == [str(self.root / 'ks999-intel-tools/ldid')]:
            self.executed = True
            self.assertEqual(kwargs['extra_env']['DYLD_PRINT_LIBRARIES'], '1')
            output = 'Usage: ldid -S'
            err = 'dyld[123]: <fixture> /usr/lib/libSystem.B.dylib\n'
        else:
            self.fail(cmd)
        return subprocess.CompletedProcess(cmd, 0, output, err)

    def test_only_verified_tool_is_published_without_brew(self):
        deps.main('X64')
        self.assertTrue(self.executed)
        self.assertEqual(self.path.read_text().strip(), str(self.root / 'ks999-intel-tools'))
        self.assertEqual(self.env.read_text().strip(), 'THEOS_PLATFORM_DEB_COMPRESSION_TYPE=gzip')

    def test_bad_digest_stops_before_execution(self):
        self.blob += b'corrupted'
        with self.assertRaisesRegex(deps.SetupError, 'SHA-256'):
            deps.main('X64')
        self.assertFalse(self.executed or self.env.exists() or self.path.exists())

    def test_wrong_binary_architecture_is_rejected(self):
        self.archs = 'arm64'
        with self.assertRaisesRegex(deps.SetupError, 'architecture'):
            deps.main('X64')
        self.assertFalse(self.executed or self.env.exists() or self.path.exists())

    def test_host_mismatch_never_falls_back(self):
        self.machine = 'arm64'
        for arch in ('X64', 'ARM', 'unknown'):
            with self.subTest(arch=arch), self.assertRaises(deps.SetupError):
                deps.main(arch)
        self.assertFalse(self.executed or self.env.exists() or self.path.exists())


class Workflow(unittest.TestCase):
    def text(self):
        return Path(os.environ.get('CI_SETUP_WORKFLOW_UNDER_TEST', ROOT / '.github/workflows/build.yml')).read_text()

    def test_native_host_selection_and_verified_transfer(self):
        text = self.text()
        self.assertIn('default: macos-15-intel\n', text)
        self.assertIn("runs-on: ${{ inputs.build_host == 'macos-15' && 'macos-15' || 'macos-15-intel' }}", text)
        build, verify = text.split('\n  verify:\n')
        self.assertIn('matrix: &build_variants', build)
        self.assertIn('matrix: *build_variants', verify)
        self.assertIn('needs: build', verify)
        self.assertIn('runs-on: ubuntu-24.04', verify)
        self.assertEqual(text.count('name: native-input-${{ matrix.build_variant }}'), 2)
        self.assertIn('collect-release.py native', build)
        self.assertNotIn('test_collect_release.py', build)
        self.assertIn('--native-receipt ./packages/native.json', verify)
        self.assertLess(verify.index('test_collect_release.py'), verify.index('collect-release.py collect'))
        self.assertLess(verify.index('collect-release.py collect'), verify.index('name: packages-${{ matrix.build_variant }}'))
        self.assertNotIn('brew install ldid dpkg xz', text)
        self.assertIn('run: python3 .github/scripts/prepare-ci-dependencies.py', text)
        self.assertIn('timeout-minutes: 8', text)

    def test_exact_verified_sdk_cache_not_floating_checkout(self):
        text = self.text()
        self.assertIn('actions/cache/restore@v4', text)
        self.assertIn('actions/cache/save@v4', text)
        self.assertIn('ks999-sdk-v1-${{ runner.os }}-${{ runner.arch }}-' + sdk.REVISION, text)
        self.assertNotIn('restore-keys:', text)
        self.assertNotIn('git clone --depth 1 --filter=blob:none --sparse', text)
        self.assertIn("steps.sdk-verified.outcome == 'success'", text)
        self.assertLess(text.index('Checkout Theos (RootHide)'), text.index('actions/cache/restore@v4'))
        self.assertLess(text.index('prepare-ci-sdk.py'), text.index('actions/cache/save@v4'))

    def test_original_validation_build_collect_upload_remain(self):
        text = self.text()
        for command in ('default: roothide', "inputs.build_variant == 'all'", "xcode-version: '16.4'",
                        'ref: 958fea4f779943505b15b93c88bb4db8d97b346d', 'submodules: recursive',
                        'for test in Tests/check-*.py; do python3 "$test" -q; done',
                        'cc -I Headers "$source" -lm -o "$binary"',
                        'python3 .github/scripts/test_collect_release.py',
                        'sh build.sh "${{ matrix.build_variant }}"',
                        'python3 .github/scripts/collect-release.py collect',
                        'uses: actions/upload-artifact@v4',
                        'run: python3 .github/scripts/test_ci_setup.py'):
            self.assertIn(command, text)


if __name__ == '__main__':
    unittest.main(verbosity=2)
