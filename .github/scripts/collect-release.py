#!/usr/bin/env python3
"""收集单环境原生构建产物，并在发布前联合校验下载的三环境制品。

native 在 Xcode 构建机记录工具链和 lipo 结果。collect 用 dpkg-deb 验证同一份 DEB，
可在单台 Mac 执行，也可用同一工作流的原生构建记录在 Linux 上执行。
verify-all 仅需 Python 3 与 dpkg-deb，不执行构建或发布。
"""
import argparse
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile

PACKAGE = "com.ygxmm.ks999"
LEGACY_PACKAGE = "com.axs.ks999"
DISPLAY_NAME = "KS999"
BASE = "Library/MobileSubstrate/DynamicLibraries"
SCHEMES = {
    "rootful": ("iphoneos-arm", BASE),
    "rootless": ("iphoneos-arm64", "var/jb/" + BASE),
    "roothide": ("iphoneos-arm64e", BASE),
}
FILTER = {"Filter": {"Bundles": ["com.jiangjia.gif"]}}
CREDIT = "ygxmm"
SUBSTRATE = {
    "rootful": "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
    "rootless": "@rpath/CydiaSubstrate.framework/CydiaSubstrate",
    "roothide": "@loader_path/.jbroot/usr/lib/libsubstrate.dylib",
}
SYSTEM_LIBS = {"/usr/lib/libobjc.A.dylib", "/usr/lib/libc++.1.dylib", "/usr/lib/libSystem.B.dylib"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def command(*args):
    return subprocess.check_output([str(a) for a in args]).decode().strip()


def digest(data):
    return hashlib.sha256(data).hexdigest()


def dylib_imports(data, order):
    """读取 LC_LOAD_* 的依赖名称；安装名称或 __cstring 中的字符串不算导入依赖。"""
    count, length = struct.unpack_from(order + "II", data, 16)
    cursor, end = 32, 32 + length
    require(end <= len(data) and count <= length // 8, "invalid Mach-O load command table")
    commands = {0xc, 0x80000018, 0x8000001f, 0x20, 0x80000023}
    imports = []
    for _ in range(count):
        require(cursor + 8 <= end, "truncated Mach-O load command")
        cmd, size = struct.unpack_from(order + "II", data, cursor)
        require(size >= 8 and size % 8 == 0 and cursor + size <= end, "invalid Mach-O load command size")
        if cmd in commands:
            require(size > 24, "truncated dylib import")
            name_offset = struct.unpack_from(order + "I", data, cursor + 8)[0]
            require(24 <= name_offset < size, "invalid dylib import name offset")
            name, nul, _ = data[cursor + name_offset:cursor + size].partition(b"\0")
            require(nul and name, "invalid dylib import name")
            imports.append({"path": name.decode("utf-8"), "required": cmd != 0x80000018})
        cursor += size
    require(cursor == end, "inconsistent Mach-O load command size")
    return imports


def fat_slices(data):
    """校验通用二进制架构表，以及两个切片的 MH_DYLIB 头和导入依赖。"""
    require(len(data) >= 8, "truncated Mach-O")
    formats = {b"\xca\xfe\xba\xbe": (">", False), b"\xbe\xba\xfe\xca": ("<", False),
               b"\xca\xfe\xba\xbf": (">", True), b"\xbf\xba\xfe\xca": ("<", True)}
    require(data[:4] in formats, "dylib must be a fat Mach-O")
    endian, wide = formats[data[:4]]
    count = struct.unpack_from(endian + "I", data, 4)[0]
    require(count == 2, "fat dylib must contain exactly arm64 and arm64e")
    entry_size = 32 if wide else 20
    table_end = 8 + count * entry_size
    require(len(data) >= table_end, "truncated fat architecture table")
    slices, regions = {}, []
    for i in range(count):
        fields = struct.unpack_from(endian + ("IIQQII" if wide else "IIIII"), data, 8 + i * entry_size)
        cpu, subtype, offset, size, alignment = fields[:5]
        subtype &= 0xFFFFFF
        require(cpu == 0x100000C and subtype in (0, 2), "unexpected fat architecture")
        require(size >= 32 and offset >= table_end and offset + size <= len(data), "invalid fat slice extent")
        require(alignment <= 30 and offset % (1 << alignment) == 0, "invalid fat slice alignment")
        require(all(offset + size <= a or offset >= b for a, b in regions), "overlapping fat slices")
        regions.append((offset, offset + size))
        thin = data[offset:offset + size]
        require(thin[:4] in (b"\xcf\xfa\xed\xfe", b"\xfe\xed\xfa\xcf"), "slice is not Mach-O 64")
        order = "<" if thin[:4] == b"\xcf\xfa\xed\xfe" else ">"
        inner_cpu, inner_subtype, filetype = struct.unpack_from(order + "III", thin, 4)
        require((inner_cpu, inner_subtype & 0xFFFFFF, filetype) == (cpu, subtype, 6),
                "fat entry does not match MH_DYLIB slice")
        arch = "arm64e" if subtype == 2 else "arm64"
        require(arch not in slices, "duplicated Mach-O slice: " + arch)
        slices[arch] = dylib_imports(thin, order)
    require(set(slices) == {"arm64", "arm64e"}, "missing arm64/arm64e slice")
    return slices


def inspect_imports(data, variant):
    slots = fat_slices(data)
    expected = SUBSTRATE[variant]
    for arch, imports in slots.items():
        for item in imports:
            path = item["path"]
            require(path == expected or path in SYSTEM_LIBS or path.startswith("/System/Library/Frameworks/"),
                    f"{variant} {arch}: unexpected dylib dependency {path}")
        require(sum(item["path"] == expected and item["required"] for item in imports) == 1,
                f"{variant} {arch}: wrong or missing Substrate dependency")
    return slots


def inspect_deb(deb, variant, version):
    arch, directory = SCHEMES[variant]
    expected = {"Package": PACKAGE, "Name": DISPLAY_NAME, "Version": version, "Architecture": arch,
                "Author": CREDIT, "Maintainer": CREDIT}
    metadata = {field: command("dpkg-deb", "--field", deb, field) for field in expected}
    require(metadata == expected, "unexpected DEB metadata: " + repr(metadata))
    payload = subprocess.check_output(["dpkg-deb", "--fsys-tarfile", str(deb)])
    regular = {}
    seen = set()
    with tarfile.open(fileobj=io.BytesIO(payload), mode="r:") as archive:
        for member in archive:
            path = PurePosixPath(member.name)
            require(not path.is_absolute() and ".." not in path.parts, "unsafe DEB payload path")
            name = str(path)
            require(name not in seen, "duplicate DEB payload path: " + name)
            seen.add(name)
            require(member.isdir() or member.isfile(), "unexpected link/special file: " + name)
            if member.isfile():
                regular[name] = archive.extractfile(member).read()
    dylib_path = directory + "/KS999.dylib"
    plist_path = directory + "/KS999.plist"
    injectables = {name for name in regular if name.endswith((".dylib", ".plist"))}
    require(injectables == {dylib_path, plist_path}, "incorrect/additional dylib or plist paths: " + repr(injectables))
    require(plistlib.loads(regular[plist_path]) == FILTER, "injection filter must target only com.jiangjia.gif")
    dylib = regular[dylib_path]
    imports = inspect_imports(dylib, variant)
    facts = {"package": PACKAGE, "name": metadata["Name"], "version": version, "architecture": arch,
             "author": metadata["Author"], "maintainer": metadata["Maintainer"],
             "install_directory": directory, "dylib_path": dylib_path, "plist_path": plist_path,
             "filter": FILTER, "mach_o_architectures": sorted(imports), "dylib_imports": imports,
             "dylib_sha256": digest(dylib), "plist_sha256": digest(regular[plist_path])}
    return facts, dylib


def toolchain_evidence(theos):
    """记录实际检出的工具链文件；RootHide 不使用 Rootless 的 /var/jb 前缀。"""
    relative = ("vendor/mod/roothide/package.mk", "vendor/mod/roothide/package/deb.mk",
                "vendor/mod/rootless/package.mk", "vendor/mod/rootless/package/deb.mk",
                "makefiles/instance/tweak.mk")
    files = {}
    for name in relative:
        data = (theos / name).read_bytes()
        files[name] = {"sha256": digest(data), "text": data.decode()}
    require(not files[relative[0]]["text"].strip(), "RootHide package.mk changed; review prefix assumptions")
    require("iphoneos-arm64e" in files[relative[1]]["text"], "RootHide architecture rule changed")
    require("THEOS_PACKAGE_INSTALL_PREFIX = /var/jb" in files[relative[2]]["text"], "Rootless prefix rule changed")
    require("iphoneos-arm64" in files[relative[3]]["text"], "Rootless architecture rule changed")
    require("/" + BASE in files[relative[4]]["text"], "default tweak install path changed")
    settings = theos / "sdks/iPhoneOS16.5.sdk/SDKSettings.plist"
    sdk_data = settings.read_bytes()
    # Theos 的 iPhoneOS16.5.sdk 目录保留了上游 16.4 元数据。
    settings_version = str(plistlib.loads(sdk_data).get("Version"))
    require(settings_version in {"16.4", "16.5"}, "unexpected SDKSettings version for iPhoneOS16.5.sdk")
    xcode = command("xcodebuild", "-version")
    require(xcode.splitlines()[0] == "Xcode 16.4", "expected Xcode 16.4")
    return {"theos_commit": command("git", "-C", theos, "rev-parse", "HEAD"),
            "scheme_files": files, "xcode": xcode, "sdk_version": "16.5",
            "sdk_settings_sha256": digest(sdk_data)}


def asset_hashes(directory):
    return {p.name: digest(p.read_bytes()) for p in sorted(directory.iterdir())
            if p.is_file() and p.name != "SHA256SUMS" and not p.name.startswith("verification-")}


def native_check(binary):
    arches = sorted(command('xcrun', 'lipo', '-archs', binary).split())
    require(arches == ['arm64', 'arm64e'], 'native lipo architecture mismatch')
    return arches


def native(args):
    """Bind Xcode's architecture check to the exact file staged by Theos."""
    deb = single_package(args)
    binary = args.staging / SCHEMES[args.variant][1] / 'KS999.dylib'
    require(binary.is_file() and not binary.is_symlink(), 'missing staged dylib')
    record = dict(source_sha=args.source_sha, version=args.version, variant=args.variant,
                  deb_sha256=digest(deb.read_bytes()), dylib_sha256=digest(binary.read_bytes()),
                  native_lipo_architectures=native_check(binary), toolchain=toolchain_evidence(args.theos))
    with args.output.open('x') as out:
        json.dump(record, out, sort_keys=True, indent=2)
    print('Native DEB SHA-256', record['deb_sha256'])


def single_package(args):
    require(re.fullmatch(r"[0-9a-f]{40}", args.source_sha), "expected full source commit SHA")
    require(command("git", "rev-parse", "HEAD") == args.source_sha, "source checkout SHA mismatch")
    packages = sorted(args.packages.glob("*.deb"))
    require(len(packages) == 1, "expected exactly one freshly built DEB, found " + str(len(packages)))
    require(packages[0].is_file() and not packages[0].is_symlink(), 'unexpected DEB file type')
    return packages[0]


def verified_native(args, deb, dylib):
    receipt = getattr(args, 'native_receipt', None)
    if receipt is None:
        with tempfile.TemporaryDirectory(prefix='ks999-lipo-') as work:
            binary = Path(work) / 'KS999.dylib'
            binary.write_bytes(dylib)
            return toolchain_evidence(args.theos), native_check(binary)
    record = json.loads(receipt.read_text())
    expected = dict(source_sha=args.source_sha, version=args.version, variant=args.variant,
                    deb_sha256=digest(deb.read_bytes()), dylib_sha256=digest(dylib),
                    native_lipo_architectures=['arm64', 'arm64e'])
    for key, value in expected.items():
        require(record.get(key) == value, 'native handoff mismatch: ' + key)
    evidence = record['toolchain']
    require(evidence['theos_commit'] == '958fea4f779943505b15b93c88bb4db8d97b346d' and
            evidence['sdk_version'] == '16.5' and evidence['xcode'].splitlines()[0] == 'Xcode 16.4',
            'native toolchain mismatch')
    require(evidence['scheme_files'] and all(digest(f['text'].encode()) == f['sha256']
            for f in evidence['scheme_files'].values()), 'invalid native scheme evidence')
    return evidence, record['native_lipo_architectures']


def collect(args):
    deb = single_package(args)
    facts, dylib = inspect_deb(deb, args.variant, args.version)
    evidence, arches = verified_native(args, deb, dylib)
    require(not args.output.exists() or not any(args.output.iterdir()), "output directory must be empty")
    args.output.mkdir(parents=True, exist_ok=True)
    filename = "{}_{}_{}.deb".format(PACKAGE, args.version, facts["architecture"])
    shutil.copyfile(deb, args.output / filename)
    if args.variant == "rootful":
        # 原样保留包内载荷字节；不重签、不用 lipo 裁剪，也不从 .theos/obj 复制。
        (args.output / "KS999.dylib").write_bytes(dylib)
    report = {"schema_version": 1, "variant": args.variant, "source_sha": args.source_sha,
              **facts, "native_lipo_architectures": sorted(arches), "toolchain": evidence,
              "assets_sha256": asset_hashes(args.output)}
    report_path = args.output / ("verification-" + args.variant + ".json")
    report_path.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    checksums = {p.name: digest(p.read_bytes()) for p in sorted(args.output.iterdir()) if p.is_file()}
    (args.output / "SHA256SUMS").write_text("".join(value + "  " + name + "\n" for name, value in checksums.items()))
    print(json.dumps({"variant": args.variant, "version": args.version, "assets": checksums}, indent=2))


def verify_all(args):
    reports = []
    for variant, (arch, _) in SCHEMES.items():
        directory = args.artifacts / ("packages-" + variant)
        report_name = "verification-" + variant + ".json"
        report = json.loads((directory / report_name).read_text())
        require(report["schema_version"] == 1 and report["variant"] == variant, "manifest identity mismatch")
        require(report["source_sha"] == args.source_sha, "source commits do not match expected SHA")
        require(report["version"] == args.version, "versions do not match expected version")
        deb_name = "{}_{}_{}.deb".format(PACKAGE, args.version, arch)
        expected = {deb_name, report_name, "SHA256SUMS"}
        if variant == "rootful":
            expected.add("KS999.dylib")
        require({p.name for p in directory.iterdir()} == expected, "unexpected/missing assets in " + variant)
        require(all(p.is_file() and not p.is_symlink() for p in directory.iterdir()), "assets must be regular files")
        require(report["assets_sha256"] == asset_hashes(directory), "asset hashes differ from manifest")
        sums = "".join(digest(p.read_bytes()) + "  " + p.name + "\n"
                       for p in sorted(directory.iterdir()) if p.name != "SHA256SUMS")
        require((directory / "SHA256SUMS").read_text() == sums, "SHA256SUMS mismatch")
        facts, dylib = inspect_deb(directory / deb_name, variant, args.version)
        require(all(report.get(k) == v for k, v in facts.items()), "DEB facts differ from manifest")
        require(report["native_lipo_architectures"] == ["arm64", "arm64e"], "missing native lipo evidence")
        if variant == "rootful":
            require((directory / "KS999.dylib").read_bytes() == dylib,
                    "standalone rootful dylib is not byte-identical to its DEB payload")
        toolchain = report["toolchain"]
        require(toolchain["sdk_version"] == "16.5" and toolchain["xcode"].splitlines()[0] == "Xcode 16.4",
                "unexpected toolchain version evidence")
        require(re.fullmatch(r"[0-9a-f]{40}", toolchain["theos_commit"]), "missing Theos revision")
        require(bool(toolchain["scheme_files"]), "missing packaging rule evidence")
        for evidence in toolchain["scheme_files"].values():
            require(digest(evidence["text"].encode()) == evidence["sha256"], "packaging rule evidence hash mismatch")
        reports.append(report)
    # 防止 Theos 分支在构建期间变化，导致一次发布混用不同版本的工具链。
    require(all(report["toolchain"] == reports[0]["toolchain"] for report in reports),
            "matrix toolchains differ; rebuild all variants from the same toolchain")
    result = {"verified": True, "source_sha": args.source_sha, "version": args.version,
              "variants": [{"variant": r["variant"], "architecture": r["architecture"],
                            "install_directory": r["install_directory"], "assets_sha256": r["assets_sha256"]}
                           for r in reports]}
    rendered = json.dumps(result, indent=2, sort_keys=True) + "\n"
    if args.output:
        require(not args.output.exists(), "verification output already exists")
        args.output.write_text(rendered)
    print(rendered, end="")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    handoff = commands.add_parser('native', help='record staged lipo and native Xcode evidence')
    handoff.add_argument('--staging', type=Path, default=Path('.theos/_'))
    one = commands.add_parser('collect', help='validate one freshly built native DEB and stage its artifact')
    one.add_argument('--native-receipt', type=Path)
    for subparser in (handoff, one):
        subparser.add_argument('--variant', choices=SCHEMES, required=True)
        subparser.add_argument('--packages', type=Path, default=Path('packages'))
        subparser.add_argument('--theos', type=Path, default=Path(os.environ.get('THEOS', 'theos-roothide')))
        subparser.add_argument('--output', type=Path, required=True)
    all_packages = commands.add_parser("verify-all", help="verify downloaded packages-{variant} directories together")
    all_packages.add_argument("--artifacts", type=Path, required=True)
    all_packages.add_argument("--output", type=Path)
    for subparser in (handoff, one, all_packages):
        subparser.add_argument("--version", required=True)
        subparser.add_argument("--source-sha", required=True)
    args = parser.parse_args()
    require(re.fullmatch(r"[0-9][A-Za-z0-9.+:~_-]*", args.version), "invalid package version")
    require(re.fullmatch(r"[0-9a-f]{40}", args.source_sha), "expected full source commit SHA")
    {'native': native, 'collect': collect, 'verify-all': verify_all}[args.command](args)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, TypeError, tarfile.TarError, plistlib.InvalidFileException,
            subprocess.CalledProcessError, struct.error) as error:
        print("release verification failed: " + str(error), file=sys.stderr)
        sys.exit(1)
