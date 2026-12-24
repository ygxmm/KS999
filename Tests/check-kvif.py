#!/usr/bin/env python3
"""Offline KVIF container checks: python3 Tests/check-kvif.py [Headers directory]."""
from pathlib import Path
from struct import pack
import subprocess
import sys
import tempfile


DRIVER = r'''
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <KS999KVIF.h>

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    size_t n = (size_t)strtoul(argv[1], NULL, 10);
    uint8_t *bytes = malloc(n ? n : 1);
    if (!bytes || fread(bytes, 1, n, stdin) != n) return 2;
    uint32_t w = 0, h = 0;
    if (ks999_kvifStillSize(bytes, n, &w, &h))
        printf("%ux%u\n", (unsigned)w, (unsigned)h);
    else
        puts("reject");
    free(bytes);
    return 0;
}
'''


def box(tag, payload=b''):
    return pack('>I4s', len(payload) + 8, tag) + payload


def full(tag, payload, version=0):
    return box(tag, pack('>B3x', version) + payload)


def sample(items=1):
    # Synthetic layout only: kvLC and mdat are opaque zeroes, not a decodable image.
    ftyp = box(b'ftyp', b'kvif' + bytes(4) + b'kvifmif1miafMA1B')
    hdlr = full(b'hdlr', bytes(4) + b'pict' + bytes(12) + b'K\0')
    pitm = full(b'pitm', pack('>H', 1))
    entries = b''.join(full(b'infe', pack('>HH4sx', i, 0, b'kvc7'), 2)
                       for i in range(1, items + 1))
    iinf = full(b'iinf', pack('>H', items) + entries)
    ispe = full(b'ispe', pack('>II', 1080, 1084))
    pixi = full(b'pixi', bytes((3, 8, 8, 8)))
    ipco = box(b'ipco', box(b'kvLC', bytes(85)) + ispe + pixi)
    ipma = full(b'ipma', pack('>IH4B', 1, 1, 3, 0x81, 2, 3))
    iprp = box(b'iprp', ipco + ipma)
    payload = bytes(39500)

    def meta(offset):
        iloc = full(b'iloc', pack('>HHHHIHII', 0x4440, 1, 1, 0, offset, 1, 0, len(payload)))
        return full(b'meta', hdlr + pitm + iloc + iinf + iprp)

    start = len(ftyp) + len(meta(0)) + 8
    return ftyp + meta(start) + box(b'mdat', payload)


def cases():
    data = sample()

    def patch(tag, delta, value):
        # Offsets relative to the fourcc, so -4 addresses the box length.
        pos = data.index(tag) + delta
        return data[:pos] + value + data[pos + len(value):]

    yield 'still', data, '1080x1084'
    yield 'portrait', patch(b'ispe', 8, pack('>II', 1440, 2560)), '1440x2560'
    yield '4k square', patch(b'ispe', 8, pack('>II', 4096, 4096)), '4096x4096'
    yield 'too many pixels', patch(b'ispe', 8, pack('>II', 4097, 4096)), 'reject'
    yield 'side limit', patch(b'ispe', 8, pack('>II', 16385, 8)), 'reject'
    yield 'wrong primary', patch(b'pitm', 8, pack('>H', 2)), 'reject'
    yield 'not a picture', patch(b'hdlr', 12, b'vide'), 'reject'
    yield 'rotation', patch(b'pixi', 0, b'irot'), 'reject'
    yield 'crop', patch(b'pixi', 0, b'clap'), 'reject'
    yield 'duplicate ftyp', data[:32] + data, 'reject'
    yield 'unbounded box', patch(b'mdat', -4, bytes(4)), 'reject'
    yield 'non-KVIF payload', b'GIF89a' + bytes(22) + b'kvif', 'reject'
    yield 'movie after mdat', data + box(b'moov', box(b'trak')), 'reject'
    yield 'compatible kvif only', patch(b'ftyp', 4, b'avif'), 'reject'
    yield 'meta inside payload', data[:32] + box(b'mdat', data[32:]), 'reject'
    yield 'ispe outside ipco', patch(b'ipco', 0, b'free'), 'reject'
    yield 'no ispe', patch(b'ispe', 0, b'free'), 'reject'
    yield 'kvc7 outside infe', patch(b'infe', 0, b'free'), 'reject'
    yield 'wrong item type', patch(b'infe', 12, b'av01'), 'reject'
    for index in (1, 256):
        yield f'protection={index}', patch(b'infe', 10, pack('>H', index)), 'reject'
    yield 'short infe', patch(b'infe', -4, pack('>I', 19)), 'reject'
    yield 'two image items', sample(2), 'reject'
    yield 'empty', b'', 'reject'
    yield 'short header', data[:7], 'reject'
    yield 'short mdat', data[:-1], 'reject'
    yield 'trailing fragment', data + bytes(7), 'reject'
    yield 'undersized child', patch(b'kvLC', -4, pack('>I', 7)), 'reject'
    yield 'child exceeds ipco', patch(b'ispe', -4, pack('>I', 37)), 'reject'
    yield 'short ispe', patch(b'ispe', -4, pack('>I', 19)), 'reject'
    yield 'oversized meta', patch(b'meta', -4, pack('>I', 0xffffffff)), 'reject'
    for field, offset in [('width', 8), ('height', 12)]:
        for value in (0, 0xffffffff):
            yield f'{field}={value}', patch(b'ispe', offset, pack('>I', value)), 'reject'


def main(headers):
    if not (headers / 'KS999KVIF.h').is_file():
        raise SystemExit(f'KS999KVIF.h not found in {headers}')
    with tempfile.TemporaryDirectory() as tmp:
        exe = Path(tmp) / 'kvif-check'
        subprocess.run(['cc', '-std=c99', '-Wall', '-Wextra', '-Werror', '-I', headers,
                        '-x', 'c', '-', '-o', exe], input=DRIVER, text=True, check=True)
        count = 0
        for name, blob, expected in cases():
            try:
                result = subprocess.run([exe, str(len(blob))], input=blob, stdout=subprocess.PIPE,
                                        check=True, timeout=5)
            except subprocess.SubprocessError as exc:
                raise SystemExit(f'{name}: {exc}') from exc
            actual = result.stdout.decode().strip()
            if actual != expected:
                raise SystemExit(f'{name}: expected {expected}, got {actual!r}')
            count += 1
        print(f'KS999KVIF: {count} cases passed (3 still, {count - 3} rejected)')


if __name__ == '__main__':
    args = [x for x in sys.argv[1:] if x != '-q']
    main(Path(args[0]) if args else Path(__file__).resolve().parents[1] / 'Headers')
