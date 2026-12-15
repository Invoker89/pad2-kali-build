#!/usr/bin/env python3
"""Make pad2-os' initramfs init log its progress to the ESP.

Why: a failing Kali boot shows a black screen and no USB, so the only readable
channel is the (writable) ESP, which recovery can mount afterwards.

Run on a disposable pad2-os checkout. Only rewrites uefi/boot/init.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ORIGINAL = 'log() { echo "caihong-boot: $*" >/dev/kmsg; echo "caihong-boot: $*"; }'

LOG_LINE_RE = re.compile(r'(?m)^log\(\) \{.*$')

PATCHED = r'''ESP_MNT=/esp
log() {
  echo "caihong-boot: $*" >/dev/kmsg
  [ -d "$ESP_MNT" ] && echo "$*" >> "$ESP_MNT/pad2-debug.log" 2>/dev/null
}
# fbcon re-renders its text buffer whenever the framebuffer is re-registered
# (simpledrm -> msm), which would print the boot text over the splash. Detach
# it before painting; fail() reattaches it for the rescue shell.
unbind_fbcon() {
  for v in /sys/class/vtconsole/vtcon*; do
    case "$(cat "$v/name" 2>/dev/null)" in
      *frame\ buffer*|*fbcon*) echo 0 > "$v/bind" 2>/dev/null || true ;;
    esac
  done
}
# DEBUG-ESP: mount the FAT ESP read-write so this boot leaves a readable log.
mount_debug_esp() {
  for u in /sys/class/block/sd*/uevent; do
    grep -qx 'PARTNAME=esp' "$u" 2>/dev/null || continue
    d=$(sed -n 's/^DEVNAME=//p' "$u")
    [ -n "$d" ] || continue
    mkdir -p "$ESP_MNT"
    mount -t vfat -o rw,umask=000 "/dev/$d" "$ESP_MNT" 2>/dev/null && return 0
  done
  return 1
}
if mount_debug_esp; then
  # With a splash installed the screen is for the picture: silence the console
  # (the ESP log and /dev/kmsg still receive every line).
  [ -f "$ESP_MNT/splash.raw" ] && { echo '1 1 1 1' > /proc/sys/kernel/printk 2>/dev/null || true; }
  log "debug: ESP mounted for logging"
  dmesg > "$ESP_MNT/dmesg-early.txt" 2>/dev/null || true
  tr '\0' ' ' < /proc/cmdline > "$ESP_MNT/kernel-cmdline.txt" 2>/dev/null || true
  # Boot splash: simpledrm exposes /dev/fb0 within ~0.3 s at the bootloader's
  # stride (12000) and caihong-splash.service repaints the stride-12032 frame
  # once msm owns the panel (~5 s into boot).
  if [ -f "$ESP_MNT/splash-early.raw" ]; then
    i=0
    while [ ! -e /dev/fb0 ] && [ $i -lt 20 ]; do sleep 0.1; i=$((i + 1)); done
    # Blank the VT buffer before painting: when msm re-registers the
    # framebuffer the console layer rebinds fbcon, and fbcon redraws this
    # buffer (the boot text) over the splash. An empty buffer keeps it black.
    printf '\033[2J\033[H' > /dev/tty0 2>/dev/null || true
    unbind_fbcon
    if cat "$ESP_MNT/splash-early.raw" > /dev/fb0 2>/dev/null; then
      log "debug: early splash painted"
    else
      log "debug: early splash failed"
    fi
  fi
else
  echo "caihong-boot: debug: ESP not writable, logging to console only"
fi'''


# Windows has no CDC-ECM driver, so an ECM gadget is invisible to it: the
# tablet's USB network came up on the device but never on the PC. RNDIS is the
# class Windows drives out of the box, so try it first.
OLD_MODPROBE = ('for m in libcomposite u_ether usb_f_ncm usb_f_acm dwc3 dwc3-qcom '
                'phy-qcom-snps-eusb2 phy-qcom-qmp-combo; do')
NEW_MODPROBE = ('for m in libcomposite u_ether usb_f_rndis usb_f_ecm usb_f_ncm usb_f_acm '
                'dwc3 dwc3-qcom phy-qcom-snps-eusb2 phy-qcom-qmp-combo; do')

# Google's 18D1:D001 makes Windows bind its ADB driver to the composite
# device, so the RNDIS interface never gets a network adapter. 0525:a4a2 is
# the classic Linux ethernet-gadget id and Windows loads RNDIS for it.
OLD_IDS = 'echo 0x18D1 > idVendor; echo 0xD001 > idProduct'
NEW_IDS = 'echo 0x0525 > idVendor; echo 0xa4a2 > idProduct'

OLD_GADGET = r'''  # CDC-ECM: macOS has a built-in driver for it (AppleUserECM); NCM as fallback.
  FN=ecm.usb0
  mkdir -p functions/$FN 2>/dev/null || { FN=ncm.usb0; mkdir -p functions/$FN; }'''
NEW_GADGET = r'''  # RNDIS first: Windows ships a driver for it, CDC-ECM it does not.
  # macOS drives ECM (AppleUserECM); NCM is the last fallback.
  FN=rndis.usb0
  mkdir -p functions/$FN 2>/dev/null || { FN=ecm.usb0; mkdir -p functions/$FN 2>/dev/null; } \
    || { FN=ncm.usb0; mkdir -p functions/$FN; }'''


def patch_gadget(text: str, init: Path) -> str:
    if OLD_IDS not in text and 'echo 0x0525 > idVendor' in text:
        print(f'{init}: gadget already patched')
        return text
    if OLD_MODPROBE not in text:
        raise SystemExit(f'{init}: modprobe list anchor not found')
    if OLD_GADGET not in text:
        raise SystemExit(f'{init}: gadget anchor not found')
    if OLD_IDS not in text:
        raise SystemExit(f'{init}: gadget id anchor not found')
    text = text.replace(OLD_MODPROBE, NEW_MODPROBE, 1)
    text = text.replace(OLD_GADGET, NEW_GADGET, 1)
    text = text.replace(OLD_IDS, NEW_IDS, 1)
    print(f'{init}: gadget prefers RNDIS (Windows) with 0525:a4a2')
    return text


def main() -> int:
    if len(sys.argv) != 2:
        raise SystemExit('usage: patch-debug-init.py /path/to/pad2-os')
    init = Path(sys.argv[1]).resolve() / 'uefi' / 'boot' / 'init'
    text = init.read_text().replace('\r\n', '\n')
    patched_gadget = patch_gadget(text, init)
    if 'DEBUG-ESP' in text:
        if patched_gadget != text:
            init.write_text(patched_gadget)
        else:
            print(f'{init}: already patched')
        return 0
    matches = LOG_LINE_RE.findall(patched_gadget)
    if len(matches) != 1:
        raise SystemExit(f'{init}: expected one log() definition, found {len(matches)}')
    text = LOG_LINE_RE.sub(lambda _m: PATCHED, patched_gadget, count=1)
    # Mark the handoff so a log that stops earlier is unambiguous.
    anchor = 'exec switch_root /newroot /sbin/init'
    if text.count(anchor) != 1:
        raise SystemExit(f'{init}: switch_root anchor not found')
    text = text.replace(anchor, 'log "debug: switch_root to installed root"\n' + anchor, 1)
    # The splash detaches fbcon, so reattach it before the rescue shell.
    fail_old = 'fail() { log "STOP: $*"; exec sh </dev/console >/dev/console 2>&1; }'
    fail_new = ('fail() { log "STOP: $*"; '
                'for v in /sys/class/vtconsole/vtcon*; do echo 1 > "$v/bind" 2>/dev/null || true; done; '
                'exec sh </dev/console >/dev/console 2>&1; }')
    if text.count(fail_old) != 1:
        raise SystemExit(f'{init}: fail() anchor not found')
    text = text.replace(fail_old, fail_new, 1)
    init.write_text(text)
    print(f'{init}: patched for ESP logging')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
