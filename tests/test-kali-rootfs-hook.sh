#!/usr/bin/env bash
# Offline unit test for scripts/kali-rootfs-hook.sh: runs it against a fake
# rootfs directory with stub chroot/chown commands (no privileges, no tablet).
set -euo pipefail

ROOT_DIR=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

mkdir -p "$T/bin" "$T/root/etc/sudoers.d" "$T/root/etc/systemd/system" "$T/root/usr/local/sbin"
cat > "$T/bin/chroot" <<'EOF'
#!/usr/bin/env bash
root=$1
shift
case "${1:-}" in
  id) echo 1000 ;;
  *) exit 0 ;;
esac
EOF
cat > "$T/bin/chown" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$T/bin/chroot" "$T/bin/chown"

PATH="$T/bin:$PATH" bash "$ROOT_DIR/scripts/kali-rootfs-hook.sh" "$T/root" >/dev/null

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

R="$T/root"
expect "brightness script executable" test -x "$R/usr/local/sbin/brightness-init.sh"
expect "brightness script sets 70%" grep -Fq 'max * 7 / 10' "$R/usr/local/sbin/brightness-init.sh"
expect "brightness-init.service exists" test -s "$R/etc/systemd/system/brightness-init.service"
expect "brightness service enabled" test "$(readlink "$R/etc/systemd/system/multi-user.target.wants/brightness-init.service")" = "../brightness-init.service"
expect "systemd-backlight masked" test "$(readlink "$R/etc/systemd/system/systemd-backlight@backlight:ktz8866-backlight.service")" = "/dev/null"
expect "udev rule rtl8xxxu -> wlanusb" grep -Fq 'NAME="wlanusb"' "$R/etc/udev/rules.d/70-rtl8xxxu-name.rules"
expect "udev rule rtw88 -> wlanac" grep -Fq 'NAME="wlanac"' "$R/etc/udev/rules.d/70-rtw88-name.rules"
expect "udev rule rtw88 -> wlanac2" grep -Fq 'NAME="wlanac2"' "$R/etc/udev/rules.d/70-rtw88-name.rules"
expect "modprobe rtw88 usb2 option" grep -Fq 'switch_usb_mode=0' "$R/etc/modprobe.d/rtw88-usb-usb2.conf"
expect "NetworkManager powersave off" grep -Fq 'wifi.powersave = 2' "$R/etc/NetworkManager/conf.d/20-wifi-powersave-off.conf"
expect "keyboard layout us,ru" grep -Fq 'XKBLAYOUT="us,ru"' "$R/etc/default/keyboard"
expect "keyboard option alt+shift" grep -Fq 'grp:alt_shift_toggle' "$R/etc/default/keyboard"
X="$R/home/kali/.config/xfce4/xfconf/xfce-perchannel-xml/keyboard-layout.xml"
expect "xfce keyboard-layout xml" test -s "$X"
expect "xfce keyboard-layout XkbLayout" grep -Fq 'value="us,ru"' "$X"
expect "xfce keyboard-layout XkbOptions" grep -Fq 'value="grp:alt_shift_toggle"' "$X"

if [ "$fail" -ne 0 ]; then
  echo "rootfs hook test: FAILED"
  exit 1
fi
echo "rootfs hook test: OK"
