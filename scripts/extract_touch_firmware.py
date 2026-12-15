#!/usr/bin/env python3
"""Extract `firmware-data-0`, verify Novatek checksum; no dtc required."""
from __future__ import annotations

import hashlib
import struct
import sys
from pathlib import Path

FDT_MAGIC = 0xD00DFEED
DTBO_MAGIC = 0xD7B7AB1E
FDT_BEGIN_NODE = 1
FDT_END_NODE = 2
FDT_PROP = 3
FDT_NOP = 4
FDT_END = 9

def u32be(data: bytes, off: int) -> int:
    return struct.unpack_from('>I', data, off)[0]

def align4(n: int) -> int:
    return (n + 3) & ~3

def skip_node_name(data: bytes, off: int) -> int:
    nul = data.index(0, off)
    return off + align4((nul - off) + 1)

def find_named_prop(fdt: bytes, wanted: str) -> bytes | None:
    if len(fdt) < 40 or u32be(fdt, 0) != FDT_MAGIC:
        return None
    off_dt_struct = u32be(fdt, 8)
    off_dt_strings = u32be(fdt, 12)
    size_dt_strings = u32be(fdt, 32)
    strings = fdt[off_dt_strings:off_dt_strings + size_dt_strings]
    off = off_dt_struct
    while off + 4 <= len(fdt):
        token = u32be(fdt, off)
        off += 4
        if token == FDT_BEGIN_NODE:
            off = skip_node_name(fdt, off)
        elif token == FDT_END_NODE:
            pass
        elif token == FDT_PROP:
            prop_len = u32be(fdt, off)
            nameoff = u32be(fdt, off + 4)
            off += 8
            value = fdt[off:off + prop_len]
            off += align4(prop_len)
            name_end = strings.index(0, nameoff)
            name = strings[nameoff:name_end].decode('utf-8', 'replace')
            if name == wanted:
                return value
        elif token == FDT_NOP:
            pass
        elif token == FDT_END:
            break
        else:
            raise ValueError(f'unknown FDT token {token} at 0x{off - 4:x}')
    return None

def verify_novatek_checksum(raw: bytes) -> bool:
    if len(raw) < 4:
        return False
    c = (sum(raw[:-4]) + len(raw) - 5) & 0xFFFFFFFF
    trailer = struct.unpack('<I', raw[-4:])[0]
    return ((-c) & 0xFFFFFFFF) == trailer

def main() -> int:
    dtbo_path = Path(sys.argv[1] if len(sys.argv) > 1 else 'dtbo.img')
    out_path = Path(sys.argv[2] if len(sys.argv) > 2 else 'csot-ppc100hb1-1.fw')
    dtbo = dtbo_path.read_bytes()
    if len(dtbo) < 32 or u32be(dtbo, 0) != DTBO_MAGIC:
        print('not Android DTBO')
        return 1

    header_size = u32be(dtbo, 8)
    dt_entry_size = u32be(dtbo, 12)
    dt_entry_count = u32be(dtbo, 16)
    dt_entries_offset = u32be(dtbo, 20)
    print(f'DTBO count={dt_entry_count} entry_size={dt_entry_size} header_size={header_size}')

    found = []
    for i in range(dt_entry_count):
        eoff = dt_entries_offset + i * dt_entry_size
        dt_size = u32be(dtbo, eoff)
        dt_offset = u32be(dtbo, eoff + 4)
        payload = dtbo[dt_offset:dt_offset + dt_size]
        if len(payload) < 40 or u32be(payload, 0) != FDT_MAGIC:
            continue
        has_novatek = b'novatek,nf_nt36532' in payload
        try:
            raw = find_named_prop(payload, 'firmware-data-0')
        except Exception as e:
            print('parse error entry', i, e)
            continue
        if raw is not None:
            ok = verify_novatek_checksum(raw)
            print(f'MATCH entry={i} novatek_in_payload={has_novatek} len={len(raw)} checksum={ok}')
            found.append(raw)

    if not found:
        print('no `firmware-data-0`, got', len(found))
        return 1
    unique = {hashlib.sha256(raw).hexdigest(): raw for raw in found}
    print('matches', len(found), 'unique payloads', len(unique))
    for digest in sorted(unique):
        print(' sha256', digest)
    if len(unique) != 1:
        print('multiple payloads; need DTBO variant selection')
        return 1
    raw = next(iter(unique.values()))
    if not verify_novatek_checksum(raw):
        print('checksum mismatch')
        return 1
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(raw)
    print(f'wrote {out_path} ({len(raw)} bytes), checksum OK')
    return 0

if __name__ == '__main__':
    raise SystemExit(main())
