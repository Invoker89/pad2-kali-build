#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Prepare an out-of-tree module build tree for the *cached* kernel.
#
#   prepare-module-build.sh [KERNEL_OUT]
#
# KERNEL_OUT defaults to pad2-os/out/kernel. Shell variables KERNEL_DIR
# (default pad2-linux) and OBJ (default /tmp/pad2-kernel-obj) are shared with
# build-kernel.sh, build-wifi-module.sh and build-panel-module.sh.
#
# The cache holds the kernel Image, the DTB, Module.symvers and the module
# tree, but not the object directory, so every module build has to recreate
# one from the cached .config. The release string (and with it the vermagic)
# must come out identical to the cached one, otherwise the module simply will
# not load on the device.
set -euo pipefail

OUT=${1:-pad2-os/out/kernel}
KERNEL_DIR=${KERNEL_DIR:-pad2-linux}
OBJ=${OBJ:-/tmp/pad2-kernel-obj}

[ -f "$OUT/kernelrelease" ] || { echo "missing $OUT/kernelrelease" >&2; exit 1; }
[ -f "$OUT/config" ] || { echo "missing $OUT/config" >&2; exit 1; }
RELEASE=$(cat "$OUT/kernelrelease")
LOCALVERSION=$(sed -n 's/^KERNEL_LOCALVERSION=//p' pad2-os/kernel.lock)
[ -n "$RELEASE" ] || { echo "empty kernelrelease" >&2; exit 1; }

mkdir -p "$OBJ"
cp "$OUT/config" "$OBJ/.config"

kmake=(make -C "$KERNEL_DIR" O="$OBJ" ARCH=arm64 LLVM=1
        "LOCALVERSION=$LOCALVERSION")
"${kmake[@]}" -s olddefconfig
"${kmake[@]}" -s modules_prepare

# CONFIG_MODVERSIONS needs the symbol CRCs of the kernel that is cached.
[ -f "$OUT/Module.symvers" ] && cp "$OUT/Module.symvers" "$OBJ/Module.symvers"

got=$("${kmake[@]}" -s kernelrelease)
if [ "$got" != "$RELEASE" ]; then
  echo "FATAL: kernelrelease '$got' != cached '$RELEASE'" >&2
  echo "       the module vermagic would not match; fix LOCALVERSION" >&2
  exit 1
fi
echo "module build tree ready for $RELEASE"
