#!/usr/bin/env python3
"""Native macOS 15 CI tools, pinned Intel binary or Apple Silicon bottles."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

PREFIX = Path('/opt/homebrew')
TAG = 'arm64_sequoia'
TOOLS = {'ldid': ('ldid',), 'dpkg': ('dpkg-deb', '--version'),
         'xz': ('xz', '--version')}
ENV = dict(os.environ, HOMEBREW_NO_AUTO_UPDATE='1',
           HOMEBREW_NO_INSTALL_CLEANUP='1', HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK='1')


class SetupError(RuntimeError):
    pass


def run(args, *, check=True, extra_env=None):
    result = subprocess.run([str(x) for x in args], text=True, capture_output=True,
                            env=dict(ENV, **(extra_env or {})), timeout=90)
    if check and result.returncode:
        raise SetupError(f'{args!r} failed ({result.returncode}): {result.stderr[-2000:]}')
    return result


def host():
    if run(['uname', '-s']).stdout.strip() != 'Darwin' or run(['uname', '-m']).stdout.strip() != 'arm64':
        raise SetupError('Requires native Darwin arm64; no cross-architecture reuse')
    version = run(['sw_vers', '-productVersion']).stdout.strip()
    if version.split('.')[0] != '15':
        raise SetupError(f'Requires macOS 15 for {TAG}, got {version}')
    brew = shutil.which('brew')
    if not brew or Path(brew) != PREFIX / 'bin/brew':
        raise SetupError(f'Requires native {PREFIX}/bin/brew, got {brew}')
    # Native bin/brew is itself a symlink into /opt/homebrew/Homebrew/bin.
    try:
        Path(brew).resolve().relative_to(PREFIX)
    except ValueError as exc:
        raise SetupError('Homebrew executable resolves outside native prefix') from exc
    if run([brew, '--prefix']).stdout.strip() != str(PREFIX):
        raise SetupError('Unexpected Homebrew prefix')
    if run([brew, '--cellar']).stdout.strip() != str(PREFIX / 'Cellar'):
        raise SetupError('Unexpected Homebrew Cellar')
    print(f'host=Darwin/arm64 macOS={version} brew={brew} '
          f'version={run([brew, "--version"]).stdout.splitlines()[0]}', flush=True)
    return brew


def old_openssl(path):
    value = str(path).lower()
    return any(token in value for token in ('openssl@1.1', 'libssl.1.1', 'libcrypto.1.1'))


def runtime_check(path, result):
    # Inspect images actually loaded by dyld, not unrelated runner-wide links.
    images = re.findall(r'^dyld(?:\[\d+\])?:.*?(/[^\r\n]+)$', result.stderr, re.MULTILINE)
    if not images:
        raise SetupError(f'Cannot verify runtime images for {path}; DYLD_PRINT_LIBRARIES produced no image list')
    for image in [path, *images]:
        if old_openssl(image) or old_openssl(Path(image).resolve()):
            raise SetupError(f'Actual tool/runtime uses forbidden OpenSSL 1.1: {path} -> {image}')
    if result.returncode not in (0, 1) or 'Library not loaded:' in result.stderr:
        raise SetupError(f'Tool/runtime loading failed: {path}: {result.stderr[-1500:]}')
    return len(images)


def dpkg_wrapper_target(path):
    try:
        wrapper = Path(path).resolve(strict=True)
        relative = wrapper.relative_to(PREFIX / 'Cellar' / 'dpkg')
        if len(relative.parts) != 3 or relative.parts[1:] != ('bin', 'dpkg-deb'):
            raise ValueError('entry is not in a dpkg keg/bin')
        keg = wrapper.parent.parent
        match = re.fullmatch(r'#!/bin/bash\nPERL5LIB="(/[A-Za-z0-9_./+@-]+)" exec "(/[A-Za-z0-9_./+@-]+)"  "\$@"\n', wrapper.read_text())
        if not match:
            raise ValueError('not the official two-line PERL5LIB/exec wrapper')
        perl, target = map(Path, match.groups())
        if any(p in ('.', '..') for value in match.groups() for p in value.split('/')):
            raise ValueError('non-canonical wrapper path')
        if (perl.resolve(strict=True) != keg / 'libexec/lib/perl5' or
                target.resolve(strict=True) != keg / 'libexec/bin/dpkg-deb' or
                not perl.is_dir() or not target.is_file() or
                old_openssl(perl) or old_openssl(target)):
            raise ValueError('target/PERL5LIB escapes the same dpkg keg')
        return target, perl
    except (OSError, ValueError, RuntimeError) as exc:
        raise SetupError(f'Untrusted dpkg-deb wrapper {path}: {exc}') from exc


def usable(formula):
    command = TOOLS[formula]
    name = command[0]
    path = shutil.which(name)
    if not path:
        return False
    native = path
    wrapper_perl = None
    architecture = run(['/usr/bin/file', '-L', '-b', path]).stdout.strip()
    if 'Mach-O' not in architecture or 'arm64' not in architecture:
        if formula != 'dpkg' or 'shell script' not in architecture:
            print(f'reject non-native {name}: {path} [{architecture}]', flush=True)
            return False
        target, wrapper_perl = dpkg_wrapper_target(path)
        native = str(target)
        architecture = run(['/usr/bin/file', '-L', '-b', native]).stdout.strip()
        if 'Mach-O' not in architecture or 'arm64' not in architecture:
            raise SetupError(f'Non-native real dpkg-deb target: {native} [{architecture}]')
    extra = {'DYLD_PRINT_LIBRARIES': '1'}
    if wrapper_perl is not None:
        extra['PERL5LIB'] = str(wrapper_perl)
    result = run([native, *command[1:]], check=False, extra_env=extra)
    loaded = runtime_check(native, result)
    output = (result.stdout + result.stderr).strip()
    # Upstream ldid with no arguments prints usage; -h is a Mach-O operation.
    good = (result.returncode == 0 if name != 'ldid' else
            result.returncode in (0, 1) and 'ldid' in output.lower() and
            ('usage' in output.lower() or '-s' in output.lower()))
    if wrapper_perl is not None:
        # A protected /bin/bash may strip DYLD_*; inspect the real Mach-O above,
        # and separately require that the exact validated business entry works.
        entry = run([path, *command[1:]], check=False,
                    extra_env={'DYLD_PRINT_LIBRARIES': '1'})
        if entry.returncode != 0 or not entry.stdout.strip():
            raise SetupError(f'Official dpkg-deb wrapper version check failed: {path} '
                             f'({entry.returncode}): {entry.stderr[-1500:]}')
    if good and output:
        print(f'reuse {name}: {path} target={native} arch=arm64 '
              f'loaded_images={loaded} [{output.splitlines()[0][:160]}]', flush=True)
        return True
    return False


def metadata(brew, name):
    if not re.fullmatch(r'[a-zA-Z0-9_+@./-]+', name) or name.startswith('-'):
        raise SetupError(f'Invalid formula name: {name!r}')
    try:
        data = json.loads(run([brew, 'info', '--json=v2', '--formula', name]).stdout)
        entries = data['formulae']
        if len(entries) != 1:
            raise ValueError('expected exactly one formula')
        info = entries[0]
        # `brew info --json=v2` can expose default-platform data plus variations.
        # Only the validated host's exact variant may override dependency fields.
        variations = info.get('variations', {})
        if variations is None:
            variations = {}
        if not isinstance(variations, dict):
            raise ValueError('invalid platform variations')
        variant = variations.get(TAG, {})
        if not isinstance(variant, dict):
            raise ValueError('invalid native platform variation')
        info = dict(info, **variant)
        for key in ('name', 'full_name', 'dependencies', 'recommended_dependencies',
                    'optional_dependencies', 'build_dependencies', 'uses_from_macos',
                    'uses_from_macos_bounds', 'requirements', 'bottle', 'versions',
                    'installed', 'options', 'pour_bottle_only_if'):
            if key not in info:
                raise ValueError(f'missing {key}')
        if not isinstance(info['options'], list) or not isinstance(info['installed'], list):
            raise ValueError('unknown formula/installed options')
        for installed in info['installed']:
            if not isinstance(installed, dict) or installed.get('used_options') != []:
                raise ValueError('non-default/unknown installed options change runtime closure')
        if info['pour_bottle_only_if'] is not None:
            raise ValueError('conditional bottle compatibility is not proven')
        if info['full_name'] != name and info['name'] != name:
            raise ValueError('formula identity mismatch')
        if not info['versions']['stable'] or info['requirements'] != []:
            raise ValueError('unknown stable version or unsupported requirements')
        for key in ('dependencies', 'recommended_dependencies', 'optional_dependencies', 'build_dependencies'):
            if not isinstance(info[key], list) or not all(isinstance(x, str) for x in info[key]):
                raise ValueError(f'invalid {key}')
        deps = list(dict.fromkeys(info['dependencies'] + info['recommended_dependencies']))
        uses, bounds = info['uses_from_macos'], info['uses_from_macos_bounds']
        if not isinstance(uses, list) or not isinstance(bounds, list) or len(uses) != len(bounds):
            raise ValueError('unknown uses_from_macos bounds')
        macos = {'big_sur': 11, 'monterey': 12, 'ventura': 13, 'sonoma': 14, 'sequoia': 15,
                 'tahoe': 26, 'catalina': 10, 'mojave': 10, 'high_sierra': 10, 'sierra': 10}
        for dep, bound in zip(uses, bounds):
            if not isinstance(bound, dict) or set(bound) - {'since'}:
                raise ValueError('unsupported macOS dependency bounds')
            since = bound.get('since')
            if since is not None and since not in macos:
                raise ValueError('unknown macOS release')
            if isinstance(dep, dict):
                if len(dep) != 1:
                    raise ValueError('invalid macOS dependency')
                dep, kind = next(iter(dep.items()))
                kinds = [kind] if isinstance(kind, str) else kind
                if not isinstance(kinds, list) or not all(isinstance(k, str) for k in kinds):
                    raise ValueError('unknown macOS dependency type')
                if set(kinds) - {'build', 'test', 'required', 'recommended'}:
                    raise ValueError('unknown macOS dependency type')
                if 'build' in kinds or 'test' in kinds:
                    continue
            if not isinstance(dep, str):
                raise ValueError('invalid macOS dependency name')
            if since and macos[since] > 15:
                deps.append(dep)
        files = info['bottle']['stable']['files']
        bottle = files.get(TAG, files.get('all'))
        if not isinstance(bottle, dict):
            raise ValueError(f'no {TAG}/all bottle')
        if bottle['cellar'] not in (':any', ':any_skip_relocation', str(PREFIX / 'Cellar')):
            raise ValueError(f'incompatible Cellar: {bottle["cellar"]}')
        if not re.fullmatch(r'[0-9a-f]{64}', bottle['sha256']) or not bottle['url'].startswith('https://'):
            raise ValueError('invalid bottle hash/url')
        return deps
    except (AttributeError, KeyError, TypeError, ValueError) as exc:
        raise SetupError(f'Cannot safely resolve {name}: {exc}') from exc


def plan(brew, roots):
    ordered, visiting, done = [], set(), set()
    def visit(name):
        if name in visiting:
            raise SetupError(f'Dependency cycle at {name}')
        if name in done:
            return
        visiting.add(name)
        for dep in metadata(brew, name):
            visit(dep)
        visiting.remove(name)
        done.add(name)
        ordered.append(name)
    for name in roots:
        visit(name)
    return ordered


def set_path(directories):
    directories = list(dict.fromkeys(map(str, directories)))
    ENV['PATH'] = os.pathsep.join(directories + [ENV.get('PATH', '')])
    os.environ['PATH'] = ENV['PATH']


def formula_bin(brew, name):
    prefix = Path(run([brew, '--prefix', name]).stdout.strip())
    try:
        if not prefix.is_absolute() or old_openssl(prefix):
            raise ValueError('invalid formula prefix')
        prefix.resolve().relative_to(PREFIX)
    except ValueError as exc:
        raise SetupError(f'Unsafe native formula prefix for {name}: {prefix}') from exc
    return prefix / 'bin'


INTEL_LDID = ('https://github.com/ProcursusTeam/ldid/releases/download/'
              'v2.1.5-procursus8/ldid_macosx_x86_64')
INTEL_SHA256 = 'd15baf446b7908b202210f3d852e8ba794c6fba4d7f83fe55f9db89b2a2ff9f6'


def prepare_intel():
    # Intel macOS 15 no longer has the required Homebrew bottles. Theos uses
    # dm.pl + gzip to pack here. The final dpkg-deb checks run on Linux.
    if (run(['uname', '-s']).stdout.strip() != 'Darwin' or
            run(['uname', '-m']).stdout.strip() != 'x86_64' or
            run(['sw_vers', '-productVersion']).stdout.strip().split('.')[0] != '15'):
        raise SetupError('Requires Intel macOS 15')
    directory = Path(os.environ['RUNNER_TEMP']) / 'ks999-intel-tools'
    directory.mkdir(mode=0o700)
    tool = directory / 'ldid'
    run(['/usr/bin/curl', '-fsSL', '--proto', '=https', '--proto-redir', '=https',
         '--max-time', '60', '--retry', '2', '-o', tool, INTEL_LDID])
    if hashlib.sha256(tool.read_bytes()).hexdigest() != INTEL_SHA256:
        raise SetupError('Intel ldid SHA-256 mismatch')
    if run(['xcrun', 'lipo', '-archs', tool]).stdout.split() != ['x86_64']:
        raise SetupError('Unexpected ldid architecture')
    tool.chmod(0o755)
    result = run([tool], check=False, extra_env={'DYLD_PRINT_LIBRARIES': '1'})
    runtime_check(tool, result)
    usage = (result.stdout + result.stderr).lower()
    if 'usage:' not in usage or 'ldid' not in usage:
        raise SetupError('Unexpected Intel ldid usage output')
    if not os.access('/usr/bin/gzip', os.X_OK):
        raise SetupError('System gzip is unavailable')
    with open(os.environ['GITHUB_PATH'], 'a') as out:
        print(directory, file=out)
    with open(os.environ['GITHUB_ENV'], 'a') as out:
        print('THEOS_PLATFORM_DEB_COMPRESSION_TYPE=gzip', file=out)
    print(f'Intel macOS 15 ldid sha256={INTEL_SHA256} dm.pl gzip', flush=True)


def main(arch='ARM64'):
    if arch == 'X64':
        return prepare_intel()
    if arch != 'ARM64':
        raise SetupError(f'Unsupported runner architecture: {arch}')
    brew = host()
    # Existing required tools first. Unrelated global openssl links are not inputs.
    missing = [name for name in TOOLS if not usable(name)]
    ordered = plan(brew, missing)
    print('bottle-only plan: ' + ', '.join(ordered), flush=True)
    for name in ordered:
        run([brew, 'fetch', '--force-bottle', '--formula', name])
    bins = {}
    for name in ordered:
        print(f'install unlinked bottle: {name}', flush=True)
        run([brew, 'install', '--force-bottle', '--formula', '--skip-link', name])
        bins[name] = formula_bin(brew, name)
        # Make earlier dependencies available without touching prefix/bin links.
        set_path([bins[name]])
    priority = (['openssl@3'] if 'openssl@3' in bins else []) + list(TOOLS) + list(reversed(ordered))
    paths = [bins[name] for name in priority if name in bins]
    paths += [Path(shutil.which(command[0])).parent for command in TOOLS.values()
              if shutil.which(command[0])]
    paths = list(dict.fromkeys(map(str, paths)))
    set_path(paths)
    for name in TOOLS:
        if not usable(name):
            raise SetupError(f'Tool self-check failed after setup: {name}')
    if os.environ.get('GITHUB_PATH'):
        # GitHub runner prepends entries in reverse file order; preserve our priority.
        with open(os.environ['GITHUB_PATH'], 'a') as stream:
            stream.write(''.join(path + '\n' for path in reversed(paths)))


if __name__ == '__main__':
    try:
        main(os.environ.get('RUNNER_ARCH', 'ARM64'))
    except (SetupError, OSError, subprocess.SubprocessError) as exc:
        print(f'CI dependency preparation failed: {exc}', file=sys.stderr)
        sys.exit(1)
