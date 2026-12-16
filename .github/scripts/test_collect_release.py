#!/usr/bin/env python3
"""仅在主机运行的测试夹具：真实 dpkg-deb、合成 Mach-O，以及模拟的 Xcode/Theos 证据。"""
import argparse
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import plistlib
import struct
import subprocess
import tempfile
import unittest
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location("collector", Path(__file__).with_name("collect-release.py"))
collector = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(collector)
VERSION = "5.2.0-123"
SHA = "a" * 40


def load_dylib(path, cmd=0xc):
    name = path.encode() + b"\0"
    size = (24 + len(name) + 7) & ~7
    return struct.pack("<6I", cmd, size, 24, 0, 0, 0) + name.ljust(size - 24, b"\0")


def fat_dylib(subtypes=(0, 2), *, variant="rootful", arm64e_extra=b""):
    slices = []
    for subtype in subtypes:
        commands = [load_dylib(collector.SUBSTRATE[variant])]
        if subtype == 2 and arm64e_extra:
            commands.append(arm64e_extra)
        body = b"".join(commands)
        slices.append(struct.pack("<8I", 0xFEEDFACF, 0x100000C, subtype, 6, len(commands), len(body), 0, 0) + body)
    offset = 8 + len(slices) * 20
    table = b""
    for subtype, data in zip(subtypes, slices):
        table += struct.pack(">IIIII", 0x100000C, subtype, offset, len(data), 0)
        offset += len(data)
    return struct.pack(">II", 0xCAFEBABE, len(slices)) + table + b"".join(slices)


class ArtifactTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="ks999-artifact-test-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def package(self, variant, *, architecture=None, version=VERSION, directory=None, filter_value=None, dylib=None,
                package_name=collector.PACKAGE, display_name=collector.DISPLAY_NAME, author=collector.CREDIT,
                conflicts=collector.LEGACY_PACKAGE, replaces=collector.LEGACY_PACKAGE):
        arch, install_dir = collector.SCHEMES[variant]
        tree = self.root / (variant + "-tree")
        control = tree / "DEBIAN"
        control.mkdir(parents=True, exist_ok=True)
        metadata = (f"Package: {package_name}\nName: {display_name}\nVersion: {version}\nArchitecture: {architecture or arch}\n"
                    f"Author: {author}\nMaintainer: {collector.CREDIT}\nDescription: synthetic fixture\n")
        for field, value in (("Conflicts", conflicts), ("Replaces", replaces)):
            if value is not None:
                metadata += f"{field}: {value}\n"
        (control / "control").write_text(metadata)
        destination = tree / (directory or install_dir)
        destination.mkdir(parents=True, exist_ok=True)
        (destination / "KS999.dylib").write_bytes(dylib if dylib is not None else fat_dylib(variant=variant))
        (destination / "KS999.plist").write_bytes(plistlib.dumps(
            filter_value if filter_value is not None else collector.FILTER))
        packages = self.root / (variant + "-packages")
        packages.mkdir(exist_ok=True)
        deb = packages / "fixture.deb"
        subprocess.run(["dpkg-deb", "--build", "--root-owner-group", str(tree), str(deb)],
                       check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return deb

    def test_all_package_schemes(self):
        for variant, (arch, directory) in collector.SCHEMES.items():
            with self.subTest(variant=variant):
                facts, dylib = collector.inspect_deb(self.package(variant), variant, VERSION)
                self.assertEqual(facts["architecture"], arch)
                self.assertEqual(facts["install_directory"], directory)
                self.assertEqual(facts["author"], "ygxmm")
                self.assertEqual(facts["maintainer"], "ygxmm")
                self.assertEqual(dylib, fat_dylib(variant=variant))

    def test_reject_unexpected_roothide_runtime_in_one_slice(self):
        binary = fat_dylib(variant="roothide", arm64e_extra=load_dylib("@loader_path/.jbroot/usr/lib/libroothide.dylib"))
        deb = self.package("roothide", dylib=binary)
        with self.assertRaisesRegex(ValueError, "roothide arm64e:.*libroothide"):
            collector.inspect_deb(deb, "roothide", VERSION)

    def test_reject_roothide_linkage_for_rootful_asset(self):
        with self.assertRaisesRegex(ValueError, "unexpected dylib dependency"):
            collector.inspect_imports(fat_dylib(variant="roothide"), "rootful")

    def test_reject_wrong_metadata(self):
        for kwargs in ({"architecture": "iphoneos-arm"}, {"version": "5.2.0-122"},
                       {"package_name": collector.LEGACY_PACKAGE}, {"display_name": "Other"},
                       {"author": "Other Author"}):
            with self.subTest(kwargs=kwargs), self.assertRaises(ValueError):
                collector.inspect_deb(self.package("rootless", **kwargs), "rootless", VERSION)

    def test_reject_roothide_rootless_prefix(self):
        with self.assertRaises(ValueError):
            collector.inspect_deb(self.package("roothide", directory="var/jb/" + collector.BASE), "roothide", VERSION)

    def test_reject_broad_injection(self):
        broad = {"Filter": {"Bundles": ["com.jiangjia.gif", "com.apple.springboard"]}}
        with self.assertRaises(ValueError):
            collector.inspect_deb(self.package("rootful", filter_value=broad), "rootful", VERSION)

    def test_reject_invalid_fat(self):
        for binary in (b"not Mach-O", fat_dylib((0,)), fat_dylib((0, 0)), fat_dylib()[:-1]):
            with self.subTest(binary=binary[:8]), self.assertRaises(ValueError):
                collector.fat_slices(binary)

    def collect_three(self):
        original = collector.command
        def fake_command(*args):
            if args[:2] == ("git", "rev-parse"):
                return SHA
            if args[:3] == ("xcrun", "lipo", "-archs"):
                return "arm64 arm64e"
            return original(*args)
        evidence_text = "fixture only; not native toolchain evidence"
        evidence = {"theos_commit": "b" * 40, "sdk_version": "16.5", "xcode": "Xcode 16.4\nBuild fixture",
                    "scheme_files": {"fixture": {"text": evidence_text, "sha256": collector.digest(evidence_text.encode())}},
                    "sdk_settings_sha256": "c" * 64}
        artifacts = self.root / "downloaded"
        for variant in collector.SCHEMES:
            deb = self.package(variant)
            args = argparse.Namespace(variant=variant, version=VERSION, source_sha=SHA,
                packages=deb.parent, theos=self.root, output=artifacts / ("packages-" + variant))
            with patch.object(collector, "command", side_effect=fake_command), \
                    patch.object(collector, "toolchain_evidence", return_value=evidence), contextlib.redirect_stdout(io.StringIO()):
                collector.collect(args)
        return argparse.Namespace(artifacts=artifacts, version=VERSION, source_sha=SHA, output=None)

    def test_native_cli_to_linux_collect_and_tamper_detection(self):
        variant = 'roothide'
        deb = self.package(variant)
        receipt = deb.parent / 'native.json'
        dest = self.root / 'checked'
        original = collector.command
        def fake_command(*args):
            if args[:2] == ('git', 'rev-parse'):
                return SHA
            if args[:3] == ('xcrun', 'lipo', '-archs'):
                return 'arm64e arm64'
            return original(*args)
        info = dict(theos_commit='958fea4f779943505b15b93c88bb4db8d97b346d', sdk_version='16.5',
                    xcode='Xcode 16.4\nBuild fixture', sdk_settings_sha256='c' * 64,
                    scheme_files={'fixture': {'text': 'test', 'sha256': collector.digest(b'test')}})
        common = ['--variant', variant, '--source-sha', SHA, '--version', VERSION,
                  '--packages', str(deb.parent)]
        stage = self.root / (variant + '-tree')
        with patch.object(collector, 'command', side_effect=fake_command), \
                patch.object(collector, 'toolchain_evidence', return_value=info), \
                contextlib.redirect_stdout(io.StringIO()):
            with patch('sys.argv', ['collector', 'native', *common, '--staging', str(stage),
                                    '--output', str(receipt)]):
                collector.main()
            with patch('sys.argv', ['collector', 'collect', *common, '--native-receipt', str(receipt),
                                    '--output', str(dest)]), patch.object(collector, 'native_check',
                                    side_effect=AssertionError('cannot call Xcode on Linux')):
                collector.main()
        self.assertEqual(next(dest.glob('*.deb')).read_bytes(), deb.read_bytes())
        data = json.loads(receipt.read_text())
        args = argparse.Namespace(source_sha=SHA, variant=variant, version=VERSION, native_receipt=receipt)
        dylib = fat_dylib(variant=variant)
        for field in ('source_sha', 'variant', 'version', 'deb_sha256', 'dylib_sha256',
                      'native_lipo_architectures'):
            with self.subTest(field=field):
                receipt.write_text(json.dumps(dict(data, **{field: 'changed'})))
                with self.assertRaisesRegex(ValueError, 'native handoff mismatch'):
                    collector.verified_native(args, deb, dylib)
        receipt.write_text(json.dumps(data))
        with self.assertRaisesRegex(ValueError, 'dylib_sha256'):
            collector.verified_native(args, deb, dylib + b'changed')
        deb.write_bytes(deb.read_bytes() + b'changed')
        with self.assertRaisesRegex(ValueError, 'deb_sha256'):
            collector.verified_native(args, deb, dylib)

    def test_collect_and_verify_all(self):
        args = self.collect_three()
        with contextlib.redirect_stdout(io.StringIO()):
            collector.verify_all(args)
        rootful = args.artifacts / "packages-rootful"
        _, extracted = collector.inspect_deb(next(rootful.glob("*.deb")), "rootful", VERSION)
        self.assertEqual((rootful / "KS999.dylib").read_bytes(), extracted)
        self.assertFalse((args.artifacts / "packages-rootless/KS999.dylib").exists())
        self.assertFalse((args.artifacts / "packages-roothide/KS999.dylib").exists())

    def test_reject_tamper_or_mixed_source(self):
        args = self.collect_three()
        args.source_sha = "d" * 40
        with self.assertRaises(ValueError):
            collector.verify_all(args)
        args.source_sha = SHA
        binary = args.artifacts / "packages-rootful/KS999.dylib"
        binary.write_bytes(binary.read_bytes() + b"tampered")
        with self.assertRaises(ValueError):
            collector.verify_all(args)

    def test_reject_stale_packages(self):
        args = self.collect_three()
        directory = args.artifacts / "packages-rootless"
        (directory / "stale.deb").write_bytes(b"stale")
        with self.assertRaises(ValueError):
            collector.verify_all(args)

    def test_reject_multiple_build_outputs(self):
        deb = self.package("rootful")
        (deb.parent / "stale.deb").write_bytes(deb.read_bytes())
        args = argparse.Namespace(source_sha=SHA, packages=deb.parent)
        with patch.object(collector, "command", return_value=SHA), self.assertRaisesRegex(ValueError, "exactly one"):
            collector.collect(args)

    def test_reject_mixed_toolchains(self):
        args = self.collect_three()
        directory = args.artifacts / "packages-roothide"
        path = directory / "verification-roothide.json"
        document = json.loads(path.read_text())
        document["toolchain"]["theos_commit"] = "e" * 40
        path.write_text(json.dumps(document))
        sums = "".join(collector.digest(p.read_bytes()) + "  " + p.name + "\n"
                       for p in sorted(directory.iterdir()) if p.name != "SHA256SUMS")
        (directory / "SHA256SUMS").write_text(sums)
        with self.assertRaisesRegex(ValueError, "toolchains differ"):
            collector.verify_all(args)

    def test_reject_mixed_version(self):
        args = self.collect_three()
        report = args.artifacts / "packages-roothide/verification-roothide.json"
        document = json.loads(report.read_text())
        document["version"] = "5.2.0-124"
        report.write_text(json.dumps(document))
        with self.assertRaises(ValueError):
            collector.verify_all(args)


if __name__ == "__main__":
    unittest.main()
