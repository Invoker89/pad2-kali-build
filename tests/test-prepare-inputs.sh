#!/usr/bin/env bash
# Smoke test for tools/prepare-inputs.sh (without --upload, no network/GitHub).
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

mkdir -p "$T/backup/gpt" "$T/backup/partitions" "$T/blobs/firmware" "$T/blobs/sensors" "$T/blobs/unit"
printf 'primary\n' > "$T/backup/gpt/sda-gpt-primary.img"
printf 'backup\n' > "$T/backup/gpt/sda-gpt-backup.img"
( cd "$T/backup/gpt" && sha256sum sda-gpt-primary.img sda-gpt-backup.img > SHA256SUMS )
printf 'fw\n' > "$T/blobs/firmware/csot-ppc100hb1-1.fw"
printf 'boot\n' > "$T/blobs/unit/stock-boot.img"
printf 'cali\n' > "$T/blobs/unit/aw_cali.bin"
printf 'sensor\n' > "$T/blobs/sensors/config"
ssh-keygen -q -t ed25519 -N '' -f "$T/key"

bash "$ROOT_DIR/tools/prepare-inputs.sh" \
  "$T/backup" "$T/blobs" "$T/key.pub" owner/repo "$T/out" > "$T/log.txt"

fail=0
expect() {
  local desc=$1
  shift
  if "$@" >/dev/null 2>&1; then
    echo "ok   $desc"
  else
    echo "FAIL $desc"
    fail=1
  fi
}

expect "pad2-blobs.tar created" test -s "$T/out/pad2-blobs.tar"
expect "pad2-blobs.tar.sha256 created" test -s "$T/out/pad2-blobs.tar.sha256"
expect "pad2-blobs.tar checksum valid" bash -c "cd '$T/out' && sha256sum -c --quiet pad2-blobs.tar.sha256"
expect "tar contains firmware" bash -c "tar -tf '$T/out/pad2-blobs.tar' | grep -qx firmware/csot-ppc100hb1-1.fw"
expect "tar contains stock-boot" bash -c "tar -tf '$T/out/pad2-blobs.tar' | grep -qx unit/stock-boot.img"
expect "tar contains sensors" bash -c "tar -tf '$T/out/pad2-blobs.tar' | grep -qx sensors/config"
expect "GPT primary copied" test -s "$T/out/sda-gpt-primary.img"
expect "GPT backup copied" test -s "$T/out/sda-gpt-backup.img"
expect "ssh pubkey copied" test -s "$T/out/ssh-public-key.pub"
expect "upload command printed" grep -Fq 'gh release upload pad2-artifacts' "$T/log.txt"

if [ "$fail" -ne 0 ]; then
  echo "prepare-inputs test: FAILED"
  exit 1
fi
echo "prepare-inputs test: OK"
