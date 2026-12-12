#!/usr/bin/env python3
"""Pinned, content-verified SDK cache; never follow untrusted links while hashing."""
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import shutil
import stat
import subprocess
import sys
import tempfile

SOURCE = 'https://github.com/theos/sdks.git'
REVISION = '0222fd5413cf4b9af096f37b4621afa2688572f7'
# Official commit's iPhoneOS16.5.sdk Git tree: independently anchors cache contents.
TREE = '81466d46b666daa04ae3d2b0b9d5324f0f621359'
SDK = 'iPhoneOS16.5.sdk'
SCHEMA = 1
MANIFEST = 'sdk-manifest-v1.json'


class SetupError(RuntimeError):
    pass


def git(*args):
    result = subprocess.run(['git', *map(str, args)], capture_output=True,
                            text=True, timeout=180, check=True)
    return result.stdout.strip()


def safe_path(name):
    if not isinstance(name, str) or not name or '\\' in name:
        raise SetupError(f'Unsafe manifest path: {name!r}')
    path = PurePosixPath(name)
    if path.is_absolute() or any(p in ('', '.', '..') for p in name.split('/')):
        raise SetupError(f'Unsafe manifest path: {name!r}')


def inventory(root):
    root = Path(root)
    if root.is_symlink() or not root.is_dir():
        raise SetupError('SDK must be a real directory')
    base = root.resolve()
    entries = {}
    def walk(directory):
        nodes = []
        for path in directory.iterdir():
            name = path.relative_to(root).as_posix()
            safe_path(name)
            mode = path.lstat().st_mode
            if stat.S_ISLNK(mode):
                target = os.readlink(path)
                if os.path.isabs(target):
                    raise SetupError(f'Absolute SDK symlink: {name}')
                try:
                    path.resolve().relative_to(base)
                except (ValueError, RuntimeError) as exc:
                    raise SetupError(f'Escaping/cyclic SDK symlink: {name}') from exc
                raw = os.fsencode(target)
                digest = hashlib.sha1(b'blob ' + str(len(raw)).encode() + b'\0' + raw).digest()
                entries[name] = {'type': 'symlink', 'target': target,
                                 'sha256': hashlib.sha256(raw).hexdigest()}
                git_mode = b'120000'
            elif stat.S_ISDIR(mode):
                digest = walk(path)
                entries[name] = {'type': 'directory'}
                git_mode = b'40000'
            elif stat.S_ISREG(mode):
                size = path.stat().st_size
                sha1 = hashlib.sha1(b'blob ' + str(size).encode() + b'\0')
                sha256 = hashlib.sha256()
                with path.open('rb') as stream:
                    for chunk in iter(lambda: stream.read(1024 * 1024), b''):
                        sha1.update(chunk)
                        sha256.update(chunk)
                executable = bool(mode & 0o111)
                entries[name] = {'type': 'file', 'size': size, 'executable': executable,
                                 'sha256': sha256.hexdigest()}
                digest = sha1.digest()
                git_mode = b'100755' if executable else b'100644'
            else:
                raise SetupError(f'Unsupported SDK entry: {name}')
            raw_name = os.fsencode(path.name)
            sort_name = raw_name + (b'/' if git_mode == b'40000' else b'')
            nodes.append((sort_name, git_mode + b' ' + raw_name + b'\0' + digest))
        raw_tree = b''.join(node for _, node in sorted(nodes))
        return hashlib.sha1(b'tree ' + str(len(raw_tree)).encode() + b'\0' + raw_tree).digest()
    tree = walk(root).hex()
    return entries, tree


def settings(root):
    path = root / 'SDKSettings.plist'
    if path.is_symlink() or not path.is_file():
        raise SetupError('SDKSettings.plist must be a regular file')
    try:
        data = plistlib.loads(path.read_bytes())
        # Upstream folder 16.5 intentionally contains Apple's 16.4 metadata.
        if data['Version'] != '16.4' or data['CanonicalName'] != 'iphoneos16.4':
            raise SetupError('Unexpected pinned SDKSettings version/identity')
    except (ValueError, KeyError, TypeError) as exc:
        raise SetupError(f'Invalid SDKSettings: {exc}') from exc


def manifest_for(root):
    settings(root)
    entries, tree = inventory(root)
    if tree != TREE:
        raise SetupError(f'SDK tree mismatch: expected {TREE}, got {tree}')
    return {'schema': SCHEMA, 'source': SOURCE, 'revision': REVISION,
            'tree': TREE, 'sdk': SDK, 'entries': entries}


def validate(cache):
    cache = Path(cache)
    path = cache / MANIFEST
    if cache.is_symlink() or path.is_symlink() or not path.is_file():
        raise SetupError('Missing/unsafe cache manifest')
    try:
        data = json.loads(path.read_text())
        for name in data['entries']:
            safe_path(name)
    except (ValueError, KeyError, TypeError) as exc:
        raise SetupError(f'Invalid cache manifest: {exc}') from exc
    actual = manifest_for(cache / SDK)
    if data != actual:
        raise SetupError('Cache source, full file list, modes or hashes differ')
    print(f'SDK verified: revision={REVISION} tree={TREE} entries={len(actual["entries"])}', flush=True)
    return actual


def fetch(cache):
    # A miss is not permission to consume partial/stale cache contents.
    cache = Path(cache)
    if cache.is_symlink() or (cache.exists() and any(cache.iterdir())):
        raise SetupError('Cache miss directory is not empty')
    cache.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='ks999-sdk-') as temp:
        repo = Path(temp) / 'source'
        git('init', repo)
        git('-C', repo, 'remote', 'add', 'origin', SOURCE)
        git('-C', repo, 'sparse-checkout', 'init', '--cone')
        git('-C', repo, 'sparse-checkout', 'set', SDK)
        git('-C', repo, 'fetch', '--depth=1', '--filter=blob:none', 'origin', REVISION)
        git('-C', repo, 'checkout', '--detach', 'FETCH_HEAD')
        if git('-C', repo, 'rev-parse', 'HEAD') != REVISION:
            raise SetupError('Fetched SDK revision mismatch')
        if git('-C', repo, 'rev-parse', f'HEAD:{SDK}') != TREE:
            raise SetupError('Fetched SDK subtree mismatch')
        manifest = manifest_for(repo / SDK)
        shutil.copytree(repo / SDK, cache / SDK, symlinks=True)
        (cache / MANIFEST).write_text(json.dumps(manifest, sort_keys=True, indent=2) + '\n')
    validate(cache)


def prepare(cache, theos, cache_hit):
    cache, theos = Path(cache), Path(theos)
    if cache_hit:
        validate(cache)  # exact hit: no network, no silent refresh on corruption
    else:
        fetch(cache)
    target = theos / 'sdks' / SDK
    if target.exists() or target.is_symlink():
        # Do not silently replace an SDK shipped by a different checkout.
        if manifest_for(target) != validate(cache):
            raise SetupError('Existing Theos SDK differs')
    else:
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copytree(cache / SDK, target, symlinks=True)
    manifest_for(target)
    print(f'Installed verified {SDK} into {target}', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cache-dir', type=Path, required=True)
    parser.add_argument('--theos', type=Path, required=True)
    parser.add_argument('--cache-hit', choices=('true', 'false'), required=True)
    args = parser.parse_args()
    prepare(args.cache_dir, args.theos, args.cache_hit == 'true')


if __name__ == '__main__':
    try:
        main()
    except (SetupError, OSError, subprocess.SubprocessError) as exc:
        print(f'CI SDK preparation failed: {exc}', file=sys.stderr)
        sys.exit(1)
