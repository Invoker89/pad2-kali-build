#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Assemble pad2-blobs.tar for the OnePlus Pad 2 (OPD2403 / caihong) from this
# unit's verified read-only backup.
#
# This is a faithful mirror of conasg/pad2-os scripts/extract/extract-blobs.sh
# with exactly ONE documented difference:
#
#   Upstream step 3 extracts four small files from odm.img / vendor.img that are
#   packed inside the stock OTA payload (dump.erofs --cat + fsck.erofs). We do
#   not ship the 7.2 GiB OTA to the build machine, so those files are taken from
#   the live /odm and /vendor mounts of the same unit, which are dm-verity
#   protected and byte-identical to the images. Everything else (blob selection,
#   alsatplg topology, debugfs persist extraction, sensor registry, sha256
#   checks) is identical to upstream.
#
# Every other upstream check is preserved: BPS striping sha256, touch firmware
# checksum, aw_cali.bin length/range, soc0 fields, sns_reg_config rewrite.
#
# Usage:
#   scripts/make-pad2-blobs.sh \
#     --backup DIR   # partitions/{persist.img,boot_a.img|boot_b.img}
#                    # inventory/{firmware,devicetree/live.dtb,system/{soc0,getprop}.txt}
#     --extra DIR    # wifi/{bdwlan.elf,regdb.bin}, odm/etc/sensor/config,
#                    # vendor/etc/sensors/{config,sns_reg_config}
#     --pad2os DIR   # pad2-os checkout (rootfs/audio/topology + scripts/lib)
#     --out DIR      # output directory (gets blobs/ and pad2-blobs.tar)
#     [--wlan-mac xx:xx:xx:xx:xx:xx] [--skip-sensors]
#
# Never touches a tablet. All reads are read-only.

set -euo pipefail

BACKUP=""
EXTRA=""
PAD2OS=""
OUT=""
WLAN_MAC="${WLAN_MAC:-}"
SKIP_SENSORS=0

while [ $# -gt 0 ]; do
  case "$1" in
    --backup)  BACKUP=$2; shift 2 ;;
    --extra)   EXTRA=$2; shift 2 ;;
    --pad2os)  PAD2OS=$2; shift 2 ;;
    --out)     OUT=$2; shift 2 ;;
    --wlan-mac) WLAN_MAC=$2; shift 2 ;;
    --skip-sensors) SKIP_SENSORS=1; shift ;;
    -h|--help) sed -n '3,30p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

[ -n "$BACKUP" ] && [ -d "$BACKUP" ] || { echo "Missing --backup DIR" >&2; exit 1; }
[ -n "$EXTRA" ]  && [ -d "$EXTRA" ]  || { echo "Missing --extra DIR" >&2; exit 1; }
[ -n "$PAD2OS" ] && [ -d "$PAD2OS" ] || { echo "Missing --pad2os DIR" >&2; exit 1; }
[ -n "$OUT" ] || { echo "Missing --out DIR" >&2; exit 1; }

# docker -v requires absolute host paths
BACKUP=$(cd "$BACKUP" && pwd)
EXTRA=$(cd "$EXTRA" && pwd)
PAD2OS=$(cd "$PAD2OS" && pwd)

FW_SRC="$BACKUP/inventory/firmware"
[ -d "$FW_SRC" ] || { echo "Missing $FW_SRC" >&2; exit 1; }

sha256_of() { sha256sum "$1" | cut -d' ' -f1; }
need() { [ -s "$1" ] || { echo "MISSING/EMPTY: $1" >&2; exit 1; }; }

WORK=$(mktemp -d "${TMPDIR:-/tmp}/pad2-blobs.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
rm -rf "$OUT/blobs"
B="$OUT/blobs"
OUT_FW="$B/firmware"
OUT_SEN="$B/sensors"
OUT_UNIT="$B/unit"
mkdir -p "$OUT_FW/qcom/sm8650/oneplus/caihong" "$OUT_FW/qcom/caihong" \
         "$OUT_FW/ath12k/WCN7850/hw2.0" "$OUT_FW/qca" "$OUT_FW/updates/qcom/vpu" \
         "$OUT_UNIT"

echo "[1/5] ADSP, CDSP, Adreno GPU/GMU, BT, Iris VPU, Camera ICP"
need "$FW_SRC/vendor_firmware_mnt/image/adsp.mdt"
need "$FW_SRC/vendor_firmware_mnt/image/cdsp.mdt"
cp "$FW_SRC"/vendor_firmware_mnt/image/adsp* "$FW_SRC"/vendor_firmware_mnt/image/cdsp* "$OUT_FW/qcom/sm8650/"
cp "$FW_SRC"/vendor_firmware/gen70900_* "$FW_SRC"/vendor_firmware/gmu_gen70900.bin "$OUT_FW/qcom/"
cp "$FW_SRC"/vendor_bt_firmware/image/hmtbtfw20.tlv "$FW_SRC"/vendor_bt_firmware/image/hmtnv20.b* "$OUT_FW/qca/"
cp "$FW_SRC/vendor_firmware/vpu33_4v.mbn" "$OUT_FW/updates/qcom/vpu/vpu33_p4.mbn"
cp "$FW_SRC/vendor_firmware/CAMERA_ICP.mbn" "$OUT_FW/qcom/sm8650/"
cp "$FW_SRC/odm_firmware/aw882xx_acf.bin" "$OUT_FW/qcom/sm8650/oneplus/caihong/"
echo "  CAMERA_ICP.mbn sha256=$(sha256_of "$OUT_FW/qcom/sm8650/CAMERA_ICP.mbn")"
echo "  vpu33_4v.mbn  sha256=$(sha256_of "$OUT_FW/updates/qcom/vpu/vpu33_p4.mbn")"

echo "[2/5] NT36532 touch firmware from live DTB (checksum validated)"
LIVE_DTB="$BACKUP/inventory/devicetree/live.dtb"
need "$LIVE_DTB"
python3 -I - "$LIVE_DTB" "$OUT_FW/csot-ppc100hb1-1.fw" <<'PYEOF'
import re, struct, subprocess, sys
dtb, dst = sys.argv[1], sys.argv[2]
dts = subprocess.run(["dtc", "-I", "dtb", "-O", "dts", dtb],
                     capture_output=True, text=True, check=True).stdout
st, path = [], None
for l in dts.splitlines():
    s = l.strip()
    m = re.match(r'(?:[\w,.-]+: )*([\w@,.+-]+|/) \{$', s)
    if m:
        st.append(m.group(1)); continue
    if s == "};":
        st and st.pop(); continue
    if s.startswith('compatible = "novatek,nf_nt36532"'):
        path = "/" + "/".join(st[1:])
assert path, "no novatek,nf_nt36532 node in " + dtb
hexs = subprocess.run(["fdtget", "-t", "bx", dtb, path, "firmware-data-0"],
                      capture_output=True, text=True, check=True).stdout
raw = bytes(int(x, 16) for x in hexs.split())
c = (sum(raw[:-4]) + len(raw) - 5) & 0xffffffff
assert (-c) & 0xffffffff == struct.unpack("<I", raw[-4:])[0], "touch firmware checksum mismatch"
open(dst, "wb").write(raw)
print(f"  touch firmware: {len(raw)} bytes (checksum OK)")
PYEOF

echo "[3/5] Camera BPS striping tables (Osilvfe caihong-linux-rootfs @ 7e26d6b5cf72)"
BPS_REV=7e26d6b5cf72d8459e3c3d5ee37fd19a968cedee
for r in 640x480 3264x2448 4208x3120; do
  f="bps-striping-bggr10-nv12-$r.bin"
  [ -s "$OUT_FW/qcom/sm8650/$f" ] || curl -fsSL \
    "https://raw.githubusercontent.com/Osilvfe/caihong-linux-rootfs/$BPS_REV/firmware/qcom/sm8650/$f" \
    -o "$OUT_FW/qcom/sm8650/$f"
done
( cd "$OUT_FW" && sha256sum -c --quiet <<'SUMS'
ba1ac810e7da1c9b0f5a3699e685092ab814d8a1b96539adbea7c2c679144e5e  qcom/sm8650/bps-striping-bggr10-nv12-640x480.bin
bbb53931e0aa59260c0d088fe987be6260bfe214188f64ed8cd34c21fcce555a  qcom/sm8650/bps-striping-bggr10-nv12-3264x2448.bin
1a4181312c0c202901d1497fcb0189ea0ca2305236fd9ee0f4ec705902ee47c4  qcom/sm8650/bps-striping-bggr10-nv12-4208x3120.bin
SUMS
)
echo "  BPS striping tables 3/3 sha256 OK"

echo "[4/5] AudioReach topology + aw_cali.bin (persist.img) in debian:trixie"
PERSIST="$BACKUP/partitions/persist.img"
need "$PERSIST"
cp "$PERSIST" "$WORK/persist.img"
chmod 444 "$WORK/persist.img"
mkdir -p "$WORK/audio-out"
docker run --rm --platform linux/arm64 \
  -v "$PAD2OS/rootfs/audio/topology:/src:ro" \
  -v "$WORK/persist.img:/persist.img:ro" \
  -v "$WORK/audio-out:/out" \
  -e "HOST_UID=$(id -u)" -e "HOST_GID=$(id -g)" \
  debian:trixie sh -ec '
    apt-get update -qq >/dev/null
    apt-get install -y -qq --no-install-recommends alsa-utils e2fsprogs >/dev/null 2>&1
    cd /src && ALSA_CONFIG_TPLG=/src alsatplg -c topology.conf -o /out/OnePlus-Pad-2-tplg.bin
    mkdir -p /out/persist
    debugfs -R "dump /media/aw_cali.bin /out/aw_cali.bin" /persist.img >/dev/null 2>&1
    debugfs -R "rdump /sensors /out/persist" /persist.img >/dev/null 2>&1
    chown -R "$HOST_UID:$HOST_GID" /out
  '
need "$WORK/audio-out/OnePlus-Pad-2-tplg.bin"
need "$WORK/audio-out/aw_cali.bin"
need "$WORK/audio-out/persist/sensors/registry/sns_reg_version"
need "$WORK/audio-out/persist/sensors/registry/parsed_file_list.csv"
cp "$WORK/audio-out/OnePlus-Pad-2-tplg.bin" "$OUT_FW/qcom/caihong/"
echo "  topology: $(stat -c%s "$OUT_FW/qcom/caihong/OnePlus-Pad-2-tplg.bin") bytes sha256=$(sha256_of "$OUT_FW/qcom/caihong/OnePlus-Pad-2-tplg.bin")"
python3 -I - "$WORK/audio-out/aw_cali.bin" <<'PYEOF'
import sys
d = open(sys.argv[1], "rb").read()
assert len(d) == 40, f"aw_cali.bin is {len(d)} bytes, expected 40"
re_vals = [int(d[i:i + 10].decode("ascii").strip()) for i in range(0, 40, 10)]
assert all(4000 <= r <= 30000 for r in re_vals), f"RE out of range: {re_vals}"
print("  aw_cali.bin RE (mOhm):", *re_vals)
PYEOF
install -m 600 "$WORK/audio-out/aw_cali.bin" "$OUT_UNIT/aw_cali.bin"

echo "[5/5] WCN7850 Wi-Fi, sensors, per-unit identity"
K="$FW_SRC/vendor_firmware_mnt/image/kiwi"
need "$K/amss20.bin"; need "$K/phy_ucode20.elf"
cp "$K/amss20.bin" "$OUT_FW/ath12k/WCN7850/hw2.0/amss.bin"
cp "$K/phy_ucode20.elf" "$OUT_FW/ath12k/WCN7850/hw2.0/m3.bin"
need "$EXTRA/wifi/bdwlan.elf"; need "$EXTRA/wifi/regdb.bin"
python3 -I "$PAD2OS/scripts/lib/ath12k-board2.py" \
  "$EXTRA/wifi/bdwlan.elf" "$EXTRA/wifi/regdb.bin" \
  "$OUT_FW/ath12k/WCN7850/hw2.0/board-2.bin"
need "$OUT_FW/ath12k/WCN7850/hw2.0/board-2.bin"
echo "  board-2.bin: $(stat -c%s "$OUT_FW/ath12k/WCN7850/hw2.0/board-2.bin") bytes"

if [ "$SKIP_SENSORS" = 0 ]; then
  rm -rf "$OUT_SEN/odm" "$OUT_SEN/vendor" "$OUT_UNIT/sensors"
  mkdir -p "$OUT_SEN/odm/etc/sensor" "$OUT_SEN/vendor/etc/sensors/socinfo" \
           "$OUT_SEN/vendor/dsp/adsp" "$OUT_UNIT/sensors"
  need "$EXTRA/odm/etc/sensor/config/json_list"
  need "$EXTRA/vendor/etc/sensors/config/json.lst"
  need "$EXTRA/vendor/etc/sensors/sns_reg_config"
  cp -a "$EXTRA/odm/etc/sensor/config" "$OUT_SEN/odm/etc/sensor/"
  cp -a "$EXTRA/vendor/etc/sensors/config" "$EXTRA/vendor/etc/sensors/sns_reg_config" \
        "$OUT_SEN/vendor/etc/sensors/"
  need "$FW_SRC/vendor_dsp/adsp/sns_tppe.so"
  cp "$FW_SRC/vendor_dsp/adsp/sns_tppe.so" "$OUT_SEN/vendor/dsp/adsp/"
  for f in hw_platform platform_subtype platform_subtype_id platform_version; do
    v=$(sed -n "s/^$f: //p" "$BACKUP/inventory/system/soc0.txt")
    [ -n "$v" ] || { echo "missing $f in inventory/system/soc0.txt" >&2; exit 1; }
    printf '%s\n' "$v" > "$OUT_SEN/vendor/etc/sensors/socinfo/$f"
  done
  python3 -I - "$OUT_SEN/vendor/etc/sensors/sns_reg_config" <<'PYEOF'
from pathlib import Path
import sys
p = Path(sys.argv[1]); s = p.read_text()
for f in ("hw_platform", "platform_subtype", "platform_subtype_id", "platform_version"):
    s = s.replace(f"/sys/devices/soc0/{f}\n", f"/vendor/etc/sensors/socinfo/{f}\n")
p.write_text(s)
assert s.count("/vendor/etc/sensors/socinfo/") == 4, "sns_reg_config socinfo rewrite incomplete"
PYEOF
  mkdir -p "$OUT_UNIT/sensors"
  cp -a "$WORK/audio-out/persist/sensors/registry" "$OUT_UNIT/sensors/registry"
  need "$OUT_UNIT/sensors/registry/sns_reg_version"
  need "$OUT_UNIT/sensors/registry/parsed_file_list.csv"
  echo "  sensors: odm=$(ls "$OUT_SEN/odm/etc/sensor/config" | wc -l) files," \
       "vendor=$(ls "$OUT_SEN/vendor/etc/sensors/config" | wc -l) files," \
       "registry=$(find "$OUT_UNIT/sensors/registry" -type f | wc -l) files"
fi

for cand in "$BACKUP/partitions/boot_b.img" "$BACKUP/partitions/boot_a.img"; do
  if [ -s "$cand" ]; then
    install -m 600 "$cand" "$OUT_UNIT/stock-boot.img"
    echo "  stock-boot.img from $(basename "$cand") sha256=$(sha256_of "$OUT_UNIT/stock-boot.img")"
    break
  fi
done
need "$OUT_UNIT/stock-boot.img"

GP="$BACKUP/inventory/system/getprop.txt"
if [ -s "$GP" ]; then
  BDA=$(sed -n 's/^\[persist\.vendor\.service\.bdroid\.bdaddr\]: \[\(.*\)\]$/\1/p' "$GP" | tr 'A-F' 'a-f')
  if echo "$BDA" | grep -qE '^([0-9a-f]{2}:){5}[0-9a-f]{2}$'; then
    (umask 077; echo "$BDA" > "$OUT_UNIT/bt_bdaddr")
    echo "  bt_bdaddr saved (value not printed)"
  else
    echo "  bt_bdaddr: not present in getprop (left unset, as upstream)"
  fi
fi
if [ -n "$WLAN_MAC" ]; then
  WLAN_MAC=$(echo "$WLAN_MAC" | tr 'A-F' 'a-f')
  echo "$WLAN_MAC" | grep -qE '^([0-9a-f]{2}:){5}[0-9a-f]{2}$' || { echo "invalid --wlan-mac" >&2; exit 1; }
  (umask 077; echo "$WLAN_MAC" > "$OUT_UNIT/wlan_mac")
  echo "  wlan_mac saved (value not printed)"
fi

chmod -R u+w,go+rX "$OUT_FW" "$OUT_SEN" "$OUT_UNIT"

echo "[pack] manifest + tar"
( cd "$B" && find firmware sensors unit -type f -print0 | sort -z | xargs -0 sha256sum > "$OUT/pad2-blobs-files.sha256" )
tar -C "$B" -cf "$OUT/pad2-blobs.tar" firmware sensors unit
( cd "$OUT" && sha256sum pad2-blobs.tar | tee pad2-blobs.tar.sha256 )
tar -tvf "$OUT/pad2-blobs.tar" > "$OUT/pad2-blobs.tar.list"
echo "[done] blobs tree: $(du -sh "$B" | cut -f1), files=$(find "$B" -type f | wc -l)"
