#!/usr/bin/env python3
"""Host-execute the production C parser; separately check ObjC wiring contracts.
No UIKit execution is claimed. Requires only Python stdlib and existing host cc.
"""
import ctypes
import pathlib
import random
import re
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = (ROOT / 'Sources/KS999Config.m').read_text()
HEADER = (ROOT / 'Sources/KS999Config.h').read_text()


def body(name):
    match = re.search(r'\b' + re.escape(name) + r'\([^;{}]*\)\s*\{', SOURCE)
    assert match, name
    start = match.end()
    depth = 1
    for index in range(start, len(SOURCE)):
        depth += (SOURCE[index] == '{') - (SOURCE[index] == '}')
        if depth == 0:
            return SOURCE[start:index]
    raise AssertionError('unclosed function: ' + name)


def contracts():
    for name, result, arg in [
        ('ks999_publishTimeColorHex', 'NSString *', 'void'),
        ('ks999_publishTimeColorForHex', 'UIColor *', 'NSString *text'),
        ('ks999_setPublishTimeColorHex', 'BOOL ', 'NSString *text'),
    ]:
        assert result + name + '(' + arg + ')' in HEADER
        body(name)
    assert '#include "KS999TimeColorCode.h"' in SOURCE
    parser = body('ks999_parsePublishTimeColor')
    assert 'NSASCIIStringEncoding allowLossyConversion:NO' in parser
    assert 'stringByTrimmingCharactersInSet:' in parser
    assert 'ks999_timeColorCodeParse(ascii.bytes, ascii.length, parsed)' in parser
    assert 'trimmed.length > 9' in parser
    for key, value in [('Enabled', 'show_publish_time'), ('Color', 'publish_time_color')]:
        assert f'KS999PublishTime{key}Key = @"com.ygxmm.ks999.{value}"' in SOURCE
    assert 'publish_time_preferences_changed' in SOURCE
    for name in ('ks999_loadPublishTimePreferencesLocked', 'ks999_publishTimeColor',
                 'ks999_publishTimeColorHex', 'ks999_publishTimeColorForHex',
                 'ks999_parsePublishTimeColor'):
        content = body(name)
        assert not re.search(r'setObject:|setBool:|ks999_notify', content), name
    load = body('ks999_loadPublishTimePreferencesLocked')
    assert '"#FFFFFFD9", 9, &parsed' in load
    assert 'ks999_parsePublishTimeColor([defaults objectForKey:KS999PublishTimeColorKey]' in load
    assert 'return ks999_publishTimeColorHexCache;' in body('ks999_publishTimeColorHex')
    setter = body('ks999_setPublishTimeColorHex')
    assert 'if (!ks999_parsePublishTimeColor(text, &parsed)) return NO;' in setter
    assert 'return ks999_commitPublishTimeColor(&parsed);' in setter
    legacy = body('ks999_setPublishTimeColor')
    assert 'if (!hex) return;' in legacy
    assert 'ks999_setPublishTimeColorHex(hex);' in legacy
    commit = body('ks999_commitPublishTimeColor')
    assert SOURCE.count('setObject:hex forKey:KS999PublishTimeColorKey') == 1
    assert 'Enabled' not in commit and 'setBool:' not in commit
    assert '@synchronized (ks999_publishTimePreferenceLock())' in commit
    for item in ('setObject:hex forKey:KS999PublishTimeColorKey',
                 'ks999_publishTimeColorHexCache = hex;',
                 'ks999_publishTimeColorCache = canonicalColor;'):
        assert item in commit
    assert re.search(r'\}\s*ks999_notifyPublishTimePreferencesChanged\(\);\s*return YES;', commit)
    assert commit.index('setObject:') < commit.index('ks999_publishTimeColorHexCache = hex;')
    notify = body('ks999_notifyPublishTimePreferencesChanged')
    assert 'dispatch_async(dispatch_get_main_queue()' in notify
    assert 'postNotificationName:KS999PublishTimePreferencesDidChangeNotification' in notify
    assert 'ks999_parsePublishTimeColor' in body('ks999_publishTimeColorForHex')
    finite = body('ks999_publishTimeFiniteRGBA')
    for component in ('r', 'g', 'b', 'a'):
        assert f'!isfinite({component})' in finite
    assert 'getWhite:' in finite and 'getRed:' in finite
    print('PASS: ObjC interface/read-only/single-commit/main-notify contracts')


class Code(ctypes.Structure):
    _fields_ = [('rgba', ctypes.c_ubyte * 4), ('hex', ctypes.c_char * 10)]


def exercise(parse):
    count = 0

    def check(data, expected=None, length=None):
        nonlocal count
        output = Code()
        ctypes.memset(ctypes.byref(output), 0xA5, ctypes.sizeof(output))
        before = bytes(output)
        size = len(data) if length is None and data is not None else (length or 0)
        result = parse(data, size, ctypes.byref(output))
        count += 1
        assert result == int(expected is not None), (data[:30] if data else data, size)
        if expected is None:
            assert bytes(output) == before, 'failed parse modified output'
        else:
            assert output.hex.decode() == expected
            assert bytes(output.rgba) == bytes.fromhex(expected[1:])

    for value, canonical in [
        (b'112233', '#112233FF'), (b'#abcdef', '#ABCDEFFF'),
        (b'aBcDeF09', '#ABCDEF09'), (b'#FFFFFFD9', '#FFFFFFD9'),
        (b'#00000000', '#00000000'), (b' \t\r\n\v\f#0123abCd \t', '#0123ABCD'),
    ]:
        check(value, canonical)
    for value in [b'', b' ', b'#', b'123', b'12345', b'1234567', b'123456789',
                  b'##123456', b'# 123456', b'12 456', b'123456Z', b'12345678Z',
                  b'#12345678tail', b'0x123456', b'+123456', b'123456\0',
                  b'12\x00345', b'123456\x80', b'\xed\xa0\x80' + b'123456',
                  b'\xed\xbf\xbf' + b'123456', '１２３４５６'.encode(),
                  b'\xff\xfe1\x002\x003\x004\x005\x006\x00']:
        check(value)
    check(None)
    check(b'123456', length=ctypes.c_size_t(-1).value)
    check(b'12345678junk', '#12345678', length=8)  # Explicit length, not strlen.
    assert not parse(b'123456', 6, None)
    check(b' ' * (1024 * 1024) + b'#abcdef' + b'\n' * 100, '#ABCDEFFF')
    check(b'x' * (1024 * 1024))
    for position in range(8):
        for byte in range(256):
            data = bytearray(b'12345678')
            data[position] = byte
            expected = '#' + bytes(data).decode().upper() if byte in b'0123456789abcdefABCDEF' else None
            check(bytes(data), expected)
    rng = random.Random(999)
    for _ in range(3000):
        data = bytes(rng.randrange(256) for _ in range(rng.randrange(25)))
        trimmed = data.strip(b' \t\r\n\v\f')
        digits = trimmed[1:] if trimmed.startswith(b'#') else trimmed
        expected = None
        if re.fullmatch(b'[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?', digits):
            expected = '#' + digits.decode().upper() + ('FF' if len(digits) == 6 else '')
        check(data, expected)
    for _ in range(3000):
        digits = bytes(rng.choice(b'0123456789aAbBcCdDeEfF') for _ in range(rng.choice((6, 8))))
        check(b'\n' + rng.choice((b'#', b'')) + digits + b'\t',
              '#' + digits.decode().upper() + ('FF' if len(digits) == 6 else ''))
    print(f'PASS: {count} production-parser cases; invalid output unchanged, NUL/surrogate/huge length covered')


if __name__ == '__main__':
    contracts()
    if '--contracts-only' in sys.argv:
        print('CONTRACTS ONLY: production C parser execution deferred to CI; no compiler installed by this test')
        raise SystemExit(0)
    with tempfile.TemporaryDirectory(prefix='ks999-color-code-') as directory:
        directory = pathlib.Path(directory)
        cfile, library = directory / 'parse.c', directory / 'parse.so'
        cfile.write_text('#include "KS999TimeColorCode.h"\n'
                         'int parse(const char *s, size_t n, KS999TimeColorCode *o) {\n'
                         '    return ks999_timeColorCodeParse(s, n, o);\n}\n')
        subprocess.run(['/usr/bin/cc', '-std=c11', '-Wall', '-Wextra', '-Werror', '-pedantic',
                        '-shared', '-fPIC', '-I', str(ROOT / 'Sources'), str(cfile),
                        '-o', str(library)], check=True)
        production = ctypes.CDLL(str(library)).parse
        production.argtypes = [ctypes.c_char_p, ctypes.c_size_t, ctypes.POINTER(Code)]
        production.restype = ctypes.c_int
        exercise(production)
