#!/usr/bin/env bash
# Local helper for the manual per-unit input path:
#   - validates your backup GPT dumps, blobs tree and SSH public key;
#   - packs pad2-blobs.tar + pad2-blobs.tar.sha256;
#   - prints (or, with --upload, runs) the `gh release` commands for YOUR
#     PRIVATE copy of pad2-kali-build.
#
# Usage:
#   tools/prepare-inputs.sh [--upload] BACKUP_DIR BLOBS_DIR SSH_PUBKEY REPO [OUT_DIR]
#
# Arguments:
#   BACKUP_DIR  pad2-backup/ from pad2-os backup_partitions.sh + collect_inventory.sh
#               (needs gpt/sda-gpt-primary.img and gpt/sda-gpt-backup.img)
#   BLOBS_DIR   blobs/ produced by upstream extract-blobs.sh
#               (firmware/, sensors/, unit/ with stock-boot.img, aw_cali.bin ...)
#   SSH_PUBKEY  your SSH public key (.pub) -> uploaded as ssh-public-key.pub
#   REPO        <owner>/<repo> of YOUR PRIVATE copy (never a public repository!)
#   OUT_DIR     output directory (default: pad2-inputs-out)
#
# This script never uploads anything unless --upload is given. Never commit
# or publish its output: it contains per-unit data from your tablet.
set -euo pipefail

UPLOAD=0
if [ "${1:-}" = "--upload" ]; then
  UPLOAD=1
  shift
fi

if [ $# -lt 4 ] || [ $# -gt 5 ]; then
  sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
fi

BACKUP=$1
BLOBS=$2
PUBKEY=$3
REPO=$4
OUT_DIR=${5:-pad2-inputs-out}

die() { echo "ERROR: $*" >&2; exit 1; }

for cmd in tar sha256sum find; do
  command -v "$cmd" >/dev/null 2>&1 || die "нужна команда '$cmd'"
done
[ -d "$BACKUP" ] || die "нет каталога BACKUP_DIR: $BACKUP"
[ -d "$BLOBS" ] || die "нет каталога BLOBS_DIR: $BLOBS"
[ -s "$PUBKEY" ] || die "нет или пуст SSH_PUBKEY: $PUBKEY"

# --- validate backup GPT dumps -------------------------------------------
for f in sda-gpt-primary.img sda-gpt-backup.img; do
  [ -s "$BACKUP/gpt/$f" ] || die "нет $BACKUP/gpt/$f (нужен полный pad2-backup от backup_partitions.sh)"
done
if [ -f "$BACKUP/gpt/SHA256SUMS" ]; then
  echo "== checking backup GPT SHA256SUMS =="
  ( cd "$BACKUP/gpt" && sha256sum -c --quiet SHA256SUMS )
else
  echo "note: $BACKUP/gpt/SHA256SUMS не найден — проверка GPT по контрольным суммам пропущена"
fi

# --- validate blobs tree ---------------------------------------------------
for f in firmware/csot-ppc100hb1-1.fw unit/stock-boot.img unit/aw_cali.bin; do
  [ -s "$BLOBS/$f" ] || die "нет $BLOBS/$f (соберите blobs/ через upstream extract-blobs.sh или workflow pad2-kali-blobs-prepare)"
done
if [ ! -d "$BLOBS/sensors" ]; then
  echo "note: $BLOBS/sensors отсутствует (--skip-sensors) — архив будет без sensors/"
fi
if [ ! -s "$BLOBS/unit/bt_bdaddr" ]; then
  echo "note: $BLOBS/unit/bt_bdaddr отсутствует — при запуске pad2-kali-native-esp укажите параметр bt_bdaddr (AA:BB:CC:DD:EE:FF)"
fi

# --- validate SSH public key ----------------------------------------------
if command -v ssh-keygen >/dev/null 2>&1; then
  ssh-keygen -l -f "$PUBKEY" >/dev/null 2>&1 || die "$PUBKEY не похож на публичный SSH-ключ (нужен .pub)"
else
  head -n 1 "$PUBKEY" | grep -qE '^(ssh-(ed25519|rsa|dss)|ecdsa-sha2-nistp(256|384|521)|sk-(ssh|ecdsa)-[a-z0-9-]+@openssh\.com) ' \
    || die "$PUBKEY не похож на публичный SSH-ключ (нужен .pub)"
fi

# --- pack ------------------------------------------------------------------
rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR"
items=(firmware unit)
if [ -d "$BLOBS/sensors" ]; then
  items=(firmware sensors unit)
fi
echo "== packing pad2-blobs.tar =="
tar -C "$BLOBS" -cf "$OUT_DIR/pad2-blobs.tar" "${items[@]}"
( cd "$OUT_DIR" && sha256sum pad2-blobs.tar > pad2-blobs.tar.sha256 )
cp "$BACKUP/gpt/sda-gpt-primary.img" "$BACKUP/gpt/sda-gpt-backup.img" "$OUT_DIR/"
cp "$PUBKEY" "$OUT_DIR/ssh-public-key.pub"
ls -lh "$OUT_DIR"
cat "$OUT_DIR/pad2-blobs.tar.sha256"

# --- upload or print commands ---------------------------------------------
if [ "$UPLOAD" = 1 ]; then
  command -v gh >/dev/null 2>&1 || die "для --upload нужен GitHub CLI (gh)"
  if ! gh release view pad2-artifacts --repo "$REPO" >/dev/null 2>&1; then
    gh release create pad2-artifacts --repo "$REPO" \
      --title "pad2-artifacts" \
      --notes "Private per-unit inputs and build artifacts. Do not publish." \
      --prerelease
  fi
  gh release upload pad2-artifacts \
    "$OUT_DIR/pad2-blobs.tar" \
    "$OUT_DIR/pad2-blobs.tar.sha256" \
    "$OUT_DIR/sda-gpt-primary.img" \
    "$OUT_DIR/sda-gpt-backup.img" \
    "$OUT_DIR/ssh-public-key.pub" \
    --repo "$REPO" --clobber
  echo "Uploaded to private release pad2-artifacts of $REPO"
else
  echo
  echo "Next steps (run in your PRIVATE repo copy; never upload to a public repo):"
  echo "  gh release view pad2-artifacts --repo $REPO >/dev/null 2>&1 || gh release create pad2-artifacts --repo $REPO --title pad2-artifacts --notes 'Private per-unit inputs and build artifacts. Do not publish.' --prerelease"
  echo "  gh release upload pad2-artifacts $OUT_DIR/pad2-blobs.tar $OUT_DIR/pad2-blobs.tar.sha256 $OUT_DIR/sda-gpt-primary.img $OUT_DIR/sda-gpt-backup.img $OUT_DIR/ssh-public-key.pub --repo $REPO --clobber"
  echo
  echo "Re-run with --upload to execute them automatically, or use the workflow strategy:"
  echo "  upload pad2-backup.tar + OTA.zip.part-* to release pad2-artifacts and run pad2-kali-blobs-prepare (see README)."
fi
