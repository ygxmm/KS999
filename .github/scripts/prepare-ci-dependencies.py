#!/usr/bin/env python3
"""Native Apple Silicon, bottle-only CI dependencies (no source fallback)."""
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


def run(args, *, check=True):
    result = subprocess.run([str(x) for x in args], text=True, capture_output=True,
                            env=ENV, timeout=90)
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


def stale_openssl(brew):
    if run([brew, 'list', '--versions', 'openssl@1.1'], check=False).returncode == 0:
        run([brew, 'unlink', 'openssl@1.1'])
    # Include dangling links and every PATH entry, not only `which openssl`.
    dirs = {PREFIX / 'bin', PREFIX / 'sbin'}
    dirs.update(Path(p) for p in ENV.get('PATH', '').split(os.pathsep) if p)
    for directory in dirs:
        for name in ('openssl', 'c_rehash'):
            path = directory / name
            if path.is_symlink():
                target = str(path.resolve())
                if 'openssl@1.1' in target or 'openssl@1.1' in os.readlink(path):
                    raise SetupError(f'Stale OpenSSL 1.1 link after unlink: {path} -> {target}')


def usable(formula):
    command = TOOLS[formula]
    name = command[0]
    path = shutil.which(name)
    if not path:
        return False
    result = run([path, *command[1:]], check=False)
    output = (result.stdout + result.stderr).strip()
    architecture = run(['/usr/bin/file', '-L', '-b', path]).stdout.strip()
    if 'Mach-O' not in architecture or 'arm64' not in architecture:
        print(f'reject non-native {name}: {path} [{architecture}]', flush=True)
        return False
    # Upstream ldid with no arguments prints usage; -h is a Mach-O operation.
    good = (result.returncode == 0 if name != 'ldid' else
            result.returncode in (0, 1) and 'ldid' in output.lower() and
            ('usage' in output.lower() or '-s' in output.lower()))
    if good and output:
        print(f'reuse {name}: {path} arch=arm64 [{output.splitlines()[0][:160]}]', flush=True)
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
        variations = info.get('variations')
        if not isinstance(variations, dict):
            raise ValueError('missing/invalid platform variations')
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


def main():
    brew = host()
    ENV['PATH'] = str(PREFIX / 'bin') + os.pathsep + ENV.get('PATH', '')
    os.environ['PATH'] = ENV['PATH']
    stale_openssl(brew)
    missing = [name for name in TOOLS if not usable(name)]
    # Preflight the ENTIRE runtime closure before any fetch/install; deps are not ignored.
    ordered = plan(brew, missing)
    print('bottle-only plan: ' + ', '.join(ordered), flush=True)
    for name in ordered:
        run([brew, 'fetch', '--force-bottle', '--formula', name])
    for name in ordered:
        print(f'install bottle: {name}', flush=True)
        run([brew, 'install', '--force-bottle', '--formula', name])
    for name in TOOLS:
        if not usable(name):
            raise SetupError(f'Tool self-check failed after setup: {name}')
    if os.environ.get('GITHUB_PATH'):
        with open(os.environ['GITHUB_PATH'], 'a') as stream:
            stream.write(str(PREFIX / 'bin') + '\n')


if __name__ == '__main__':
    try:
        main()
    except (SetupError, OSError, subprocess.SubprocessError) as exc:
        print(f'CI dependency preparation failed: {exc}', file=sys.stderr)
        sys.exit(1)
