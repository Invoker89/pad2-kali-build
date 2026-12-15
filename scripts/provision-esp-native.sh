#!/usr/bin/env bash
# Build a FAT32 ESP image for the UEFI Shelf's NATIVE Linux path:
#   \EFI\PAD2\LINUX\{Image.efi,pad2.dtb,initrd.gz,cmdline.utf16,LINUX.BIN}
# plus BOOT0.BIN/BOOT1.BIN entries (Kali = native Linux, Android = boot slots).
#
# Unlike a UKI ('efi' kind, one .efi file), this path has the Shelf itself supply
# the initrd and device tree to the kernel.
#
# Usage:
#   provision-esp-native.sh --layout esp-layout.json --files LINUX_FILES_DIR \
#     --output esp-native.img [--label Kali] [--default linux|android] \
#     [--managed-entries pad2-os/uefi/boot/managed-entries.py]
#
# Offline only; writes nothing but --output.
set -euo pipefail

SECTOR_SIZE=4096
LAYOUT=""
FILES=""
OUTPUT=""
LABEL="Kali"
DEFAULT_OS="linux"
MANAGED="pad2-os/uefi/boot/managed-entries.py"
PART_NUM=""; PART_START=""; PART_SIZE=""; PART_GUID=""

while [ $# -gt 0 ]; do
  case "$1" in
    --layout) LAYOUT=$2; shift 2 ;;
    --files) FILES=$2; shift 2 ;;
    --output) OUTPUT=$2; shift 2 ;;
    --label) LABEL=$2; shift 2 ;;
    --default) DEFAULT_OS=$2; shift 2 ;;
    --managed-entries) MANAGED=$2; shift 2 ;;
    --part-number) PART_NUM=$2; shift 2 ;;
    --part-start) PART_START=$2; shift 2 ;;
    --part-size) PART_SIZE=$2; shift 2 ;;
    --part-guid) PART_GUID=$2; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 1 ;;
  esac
done

[ -n "$FILES" ] && [ -d "$FILES" ] || { echo "missing --files DIR" >&2; exit 1; }
[ -n "$OUTPUT" ] || { echo "missing --output FILE" >&2; exit 1; }
[ -f "$MANAGED" ] || { echo "missing managed-entries.py at $MANAGED" >&2; exit 1; }
case "$DEFAULT_OS" in linux|android) ;; *) echo "--default must be linux|android" >&2; exit 1 ;; esac
for f in Image.efi pad2.dtb initrd.gz cmdline.utf16 LINUX.BIN; do
  [ -f "$FILES/$f" ] || { echo "missing $FILES/$f" >&2; exit 1; }
done
command -v mkfs.vfat mmd mcopy fsck.fat python3 >/dev/null || { echo "need dosfstools + mtools + python3" >&2; exit 1; }

if [ -n "$LAYOUT" ]; then
  [ -f "$LAYOUT" ] || { echo "missing --layout $LAYOUT" >&2; exit 1; }
  read -r PART_NUM PART_START PART_SIZE PART_GUID SECTOR_SIZE <<EOF
$(python3 -I - "$LAYOUT" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
e = d.get("esp") or sys.exit("esp-layout.json has no 'esp' entry")
print(e["partition"], e["start"], e["size"], e["guid"], d.get("sector_size", 4096))
PY
)
EOF
fi
[ -n "$PART_NUM" ] && [ -n "$PART_START" ] && [ -n "$PART_SIZE" ] && [ -n "$PART_GUID" ] || {
  echo "need --layout or explicit --part-number/--part-start/--part-size/--part-guid" >&2
  exit 1
}

T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

python3 -I - "$T/entries.json" "$DEFAULT_OS" "$LABEL" <<'PY'
import json, sys
out, default_os, label = sys.argv[1:]
linux_entry = {"number": 1, "label": label, "kind": "linux"}
android_entry = {"number": 0, "label": "Android", "kind": "android"}
entries = [linux_entry, android_entry] if default_os == "linux" else [android_entry, linux_entry]
json.dump({"timeout": 15, "entries": entries}, open(out, "w"), indent=2)
PY

python3 -I "$MANAGED" --config "$T/entries.json" --generation 1 --output "$T/BOOT0.BIN"
cp "$T/BOOT0.BIN" "$T/BOOT1.BIN"

IMG_BYTES=$((PART_SIZE * SECTOR_SIZE))
mkdir -p "$(dirname "$OUTPUT")"
truncate -s "$IMG_BYTES" "$T/esp.img"
mkfs.vfat -F 32 -S "$SECTOR_SIZE" -n PAD2ESP "$T/esp.img" >/dev/null
MTOOLS_SKIP_CHECK=1 mmd -i "$T/esp.img" ::/EFI ::/EFI/PAD2 ::/EFI/PAD2/LINUX
MTOOLS_SKIP_CHECK=1 mcopy -i "$T/esp.img" "$T/BOOT0.BIN" "::/EFI/PAD2/BOOT0.BIN"
MTOOLS_SKIP_CHECK=1 mcopy -i "$T/esp.img" "$T/BOOT1.BIN" "::/EFI/PAD2/BOOT1.BIN"
for f in Image.efi pad2.dtb initrd.gz cmdline.utf16 LINUX.BIN; do
  MTOOLS_SKIP_CHECK=1 mcopy -i "$T/esp.img" "$FILES/$f" "::/EFI/PAD2/LINUX/$f"
done
# Optional boot splash painted by the initramfs into /dev/fb0.
for s in splash.raw splash-early.raw; do
  if [ -f "$FILES/$s" ]; then
    MTOOLS_SKIP_CHECK=1 mcopy -i "$T/esp.img" "$FILES/$s" "::/$s"
  fi
done
fsck.fat -n "$T/esp.img" >/dev/null
mv "$T/esp.img" "$OUTPUT"
echo "[provision-esp-native] $OUTPUT ($IMG_BYTES bytes, ${PART_SIZE} x ${SECTOR_SIZE}B)"
sha256sum "$OUTPUT"
