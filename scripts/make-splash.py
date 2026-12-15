#!/usr/bin/env python3
"""Build a 3000x2120 boot splash for the tablet's /dev/fb0.

The framebuffer is 32bpp with a stride of 12032 bytes (row = 12000, 32 bytes of
padding), so the raw file must carry that padding or every row shifts.

    make-splash.py BG.png OUT.raw [LOGO.png]

BG.png is cover-cropped to the panel aspect. With a LOGO the Kali mark and
caption are composited on top; without one the background is used as is.
"""
import os
import subprocess
import sys

W, H = 3000, 2120
STRIDE = 12032


def main() -> int:
    if len(sys.argv) not in (3, 4):
        raise SystemExit('usage: make-splash.py BG.png OUT.raw [LOGO.png]')
    bg, out = sys.argv[1], sys.argv[2]
    logo = sys.argv[3] if len(sys.argv) == 4 else ''
    for p in (bg, logo):
        if p and not os.path.exists(p):
            raise SystemExit(f'missing image {p}')

    png = out + '.png'
    cmd = [
        'convert', bg, '-resize', f'{W}x{H}^', '-gravity', 'center',
        '-extent', f'{W}x{H}',
    ]
    if logo:
        cmd += [
            '(', logo, '-resize', '1400x1400', ')',
            '-gravity', 'center', '-geometry', '+0-70', '-composite',
            '-gravity', 'center', '-pointsize', '122', '-fill', '#c9d1d9',
            '-annotate', '+0+540', 'Kali Linux',
        ]
    cmd += ['-depth', '8', 'png32:' + png]
    res = subprocess.run(cmd, capture_output=True)
    if res.returncode != 0:
        sys.stderr.write(res.stderr.decode('utf-8', 'replace'))
        return 1

    raw = subprocess.check_output(['convert', png, '-depth', '8', 'bgra:-'])
    row = W * 4
    pad = STRIDE - row
    if pad < 0:
        raise SystemExit('stride smaller than a row')
    with open(out, 'wb') as f:
        for y in range(H):
            f.write(raw[y * row:(y + 1) * row])
            if pad:
                f.write(b'\x00' * pad)
    # The early simpledrm framebuffer is registered with the bootloader's
    # stride (12000, no padding) and only msm later switches the panel to
    # 12032. Paint this variant immediately and the padded one after msm.
    early = out[:-4] + '-early.raw' if out.endswith('.raw') else out + '-early.raw'
    with open(early, 'wb') as f:
        for y in range(H):
            f.write(raw[y * row:(y + 1) * row])
    print('splash', out, os.path.getsize(out), 'row', row, 'pad', pad)
    print('splash', early, os.path.getsize(early), 'row', row)
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
