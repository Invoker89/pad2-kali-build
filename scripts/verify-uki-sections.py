#!/usr/bin/env python3
"""Verify a UKI PE/COFF image carries the sections the UEFI Shelf requires."""
from __future__ import annotations

import struct
import sys
from pathlib import Path

REQUIRED = ('.linux', '.initrd', '.dtb', '.cmdline', '.osrel')


def sections(path: Path) -> list[str]:
    data = path.read_bytes()
    if data[:2] != b'MZ':
        raise SystemExit(f'{path}: not a PE image')
    pe = struct.unpack_from('<I', data, 0x3C)[0]
    if data[pe:pe + 4] != b'PE\0\0':
        raise SystemExit(f'{path}: missing PE signature')
    nsec = struct.unpack_from('<H', data, pe + 6)[0]
    opt = struct.unpack_from('<H', data, pe + 20)[0]
    sec = pe + 24 + opt
    out = []
    for i in range(nsec):
        off = sec + i * 40
        out.append(data[off:off + 8].rstrip(b'\0').decode('ascii', 'replace'))
    return out


def main() -> int:
    if len(sys.argv) != 2:
        raise SystemExit('usage: verify-uki-sections.py CANDIDATE.efi')
    path = Path(sys.argv[1])
    if not path.is_file():
        raise SystemExit(f'missing UKI {path}')
    names = sections(path)
    print('UKI sections:', ' '.join(names))
    missing = [n for n in REQUIRED if n not in names]
    if missing:
        raise SystemExit('missing required sections: ' + ', '.join(missing))
    print('UKI required sections: OK')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
