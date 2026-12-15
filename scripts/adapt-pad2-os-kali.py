#!/usr/bin/env python3
"""Prepare an untested Kali variant of pad2-os' Debian rootfs builder.

Run on a disposable checkout, not on a system you need to keep.
Only rewrites rootfs/build-rootfs.sh and scripts/build/build-rootfs.sh.
"""
from __future__ import annotations

import sys
from pathlib import Path

KALI_MMDEBSTRAP = r'''KALI_PACKAGES=${KALI_PACKAGES:-kali-linux-default,kali-desktop-xfce}
KALI_PKGS="$PKGS,$KALI_PACKAGES,kali-archive-keyring"
KALI_KEYRING=()
[ -f /usr/share/keyrings/kali-archive-keyring.gpg ] && KALI_KEYRING=(--keyring=/usr/share/keyrings/kali-archive-keyring.gpg)
KALI_MIRROR=${KALI_MIRROR:-https://kali.download/kali}

mmdebstrap --variant=minbase --include="$KALI_PKGS" --components=main,contrib,non-free,non-free-firmware "${KALI_KEYRING[@]}" "${HOOK[@]}" kali-rolling "$R" \
  "$KALI_MIRROR"'''

DEBIAN_MMDEBSTRAP = r'''mmdebstrap --variant=minbase --include="$PKGS" --components=main,non-free-firmware "${HOOK[@]}" trixie "$R" \
  http://deb.debian.org/debian "deb http://security.debian.org/debian-security trixie-security main non-free-firmware"'''


def replace_once(text: str, old: str, new: str, what: str) -> str:
    count = text.count(old)
    if count != 1:
        raise SystemExit(f"{what}: expected exactly one match, got {count}")
    return text.replace(old, new, 1)


def main() -> int:
    if len(sys.argv) != 2:
        raise SystemExit("usage: adapt-pad2-os-kali.py /path/to/disposable/pad2-os")
    root = Path(sys.argv[1]).resolve()
    rootfs = root / "rootfs" / "build-rootfs.sh"
    outer = root / "scripts" / "build" / "build-rootfs.sh"
    for p in (rootfs, outer):
        if not p.is_file():
            raise SystemExit(f"missing {p}")

    inner_text = rootfs.read_text()
    inner_text = replace_once(inner_text, DEBIAN_MMDEBSTRAP, KALI_MMDEBSTRAP, str(rootfs))
    inner_text = inner_text.replace(
        "# Build a Debian Trixie (arm64) root filesystem image",
        "# Build a Kali rolling (arm64) root filesystem image; pad2-os hardware glue retained",
        1,
    )
    rootfs.write_text(inner_text)

    outer_text = outer.read_text()
    outer_text = replace_once(
        outer_text,
        "debian:trixie",
        "kalilinux/kali-rolling",
        f"{outer} Docker image",
    )
    # CI runs the build in a disposable container without CAP_SYS_ADMIN, so
    # mmdebstrap cannot mount /proc and package postinst scripts fail
    # (systemd-tmpfiles, java, screen, ...). --privileged restores that inside
    # this throwaway container only; the runner itself is unaffected.
    outer_text = replace_once(
        outer_text,
        "exec docker run --rm --platform linux/arm64 \\\n",
        "exec docker run --rm --privileged --platform linux/arm64 \\\n",
        f"{outer} docker privileges",
    )
    outer_text = outer_text.replace(
        "# Build the Debian Trixie arm64 rootfs image for OnePlus Pad 2 (caihong).",
        "# Build a Kali rolling arm64 rootfs image for OnePlus Pad 2 (caihong).",
        1,
    )
    outer_text = replace_once(
        outer_text,
        '  -e "SUSPEND=${SUSPEND:-1}" \\\n',
        '  -e "SUSPEND=${SUSPEND:-1}" \\\n'
        '  -e "KALI_PACKAGES=${KALI_PACKAGES:-kali-linux-default,kali-desktop-xfce}" \\\n'
        '  -e "KALI_MIRROR=${KALI_MIRROR:-https://kali.download/kali}" \\\n'
        '  -e "ROOTFS_HOOK=${ROOTFS_HOOK:-}" \\\n',
        f"{outer} KALI_PACKAGES/KALI_MIRROR/ROOTFS_HOOK passthrough",
    )
    outer.write_text(outer_text)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
