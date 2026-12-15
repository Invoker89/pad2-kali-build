#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Rebuild drivers/gpu/drm/panel/panel-novatek-nt36532.ko for the cached kernel
# and drop it into the module tree the initramfs is built from.
#
#   build-panel-module.sh [KERNEL_OUT]
#
# KERNEL_OUT defaults to pad2-os/out/kernel. KERNEL_DIR (default pad2-linux)
# and OBJ (default /tmp/pad2-kernel-obj) are shared with build-kernel.sh and
# build-wifi-module.sh.
#
# The panel driver is a module, so the patch in scripts/patch-nt36532.py only
# needs this one .ko rebuilt: the kernel Image, the DTB and every other module
# stay the ones in the cache. The module is built out-of-tree from a copy, so
# the kernel source tree is left untouched.
set -euo pipefail

OUT=${1:-pad2-os/out/kernel}
KERNEL_DIR=${KERNEL_DIR:-pad2-linux}
OBJ=${OBJ:-/tmp/pad2-kernel-obj}

RELEASE=$(cat "$OUT/kernelrelease")
LOCALVERSION=$(sed -n 's/^KERNEL_LOCALVERSION=//p' pad2-os/kernel.lock)

SRC=$KERNEL_DIR/drivers/gpu/drm/panel/panel-novatek-nt36532.c
[ -f "$SRC" ] || { echo "missing $SRC" >&2; exit 1; }
python3 scripts/patch-nt36532.py "$SRC"

bash scripts/prepare-module-build.sh "$OUT"

# Build the patched driver as an out-of-tree module against the cached kernel
# configuration. The source tree itself stays clean.
MOD=/tmp/panelmod
rm -rf "$MOD"
mkdir -p "$MOD"
cp "$SRC" "$MOD/"
printf 'obj-m += panel-novatek-nt36532.o\n' > "$MOD/Kbuild"

echo "=== panel-novatek-nt36532 for $RELEASE"
if ! make -C "$KERNEL_DIR" O="$OBJ" ARCH=arm64 LLVM=1 \
        "LOCALVERSION=$LOCALVERSION" M="$MOD" KBUILD_MODPOST_WARN=1 \
        modules > /tmp/panel.log 2>&1; then
  echo "FATAL: panel-novatek-nt36532 did not build" >&2
  grep -m 20 -E 'error|Error' /tmp/panel.log >&2 || tail -n 20 /tmp/panel.log >&2
  exit 1
fi

ko=$MOD/panel-novatek-nt36532.ko
[ -f "$ko" ] || { echo "FATAL: build produced no .ko" >&2; exit 1; }
echo "vermagic: $(modinfo -F vermagic "$ko")"

dest=$(find "$OUT/modroot/lib/modules/$RELEASE" -name 'panel-novatek-nt36532.ko*' | head -1)
if [ -z "$dest" ]; then
  echo "FATAL: no installed panel-novatek-nt36532.ko in $OUT/modroot" >&2
  exit 1
fi
case "$dest" in
  *.zst) zstd -q -19 -f -o "$dest" "$ko" ;;
  *) install -m 644 "$ko" "$dest" ;;
esac
depmod -b "$OUT/modroot" "$RELEASE"
echo "installed ${dest#"$OUT/modroot"/} ($(stat -c %s "$dest") bytes)"
