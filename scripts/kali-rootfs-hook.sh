#!/usr/bin/env bash
# Runs inside the Kali rootfs chroot (ROOTFS_HOOK contract of pad2-os):
# create the desktop user, grant sudo, enable autologin and a graphical target,
# and bake the OnePlus Pad 2 (caihong) defaults into the image:
#   - 70 % backlight at boot (systemd-backlight masked, brightness-init.service)
#   - stable USB Wi-Fi dongle names (wlanusb / wlanac / wlanac2; ath12k = wlan0)
#   - rtw88 USB dongles in USB2 mode (switch_usb_mode=0)
#   - Wi-Fi powersave off
#   - us,ru keyboard layout with Alt+Shift toggle (system + Xfce xfconf)
# Only affects the offline image; never touches a tablet.
set -euo pipefail

R=$1
USER_NAME=${KALI_USER:-kali}
USER_PASS=${KALI_PASSWORD:-kali}

if ! chroot "$R" id -u "$USER_NAME" >/dev/null 2>&1; then
  for g in video input render audio netdev; do
    chroot "$R" groupadd -f "$g"
  done
  chroot "$R" useradd -m -s /bin/bash -c "Kali" \
    -G video,input,render,audio,netdev "$USER_NAME"
  printf '%s:%s\n' "$USER_NAME" "$USER_PASS" | chroot "$R" chpasswd
fi

printf '%s ALL=(ALL) ALL\n' "$USER_NAME" > "$R/etc/sudoers.d/10-kali"
chmod 440 "$R/etc/sudoers.d/10-kali"
chroot "$R" groupadd -f autologin
chroot "$R" usermod -aG autologin "$USER_NAME"

if [ -x "$R/usr/sbin/lightdm" ]; then
  mkdir -p "$R/etc/lightdm/lightdm.conf.d"
  printf '[Seat:*]\nautologin-user=%s\nautologin-user-timeout=0\n' "$USER_NAME" \
    > "$R/etc/lightdm/lightdm.conf.d/10-caihong-autologin.conf"
  chroot "$R" systemctl enable lightdm >/dev/null 2>&1 || true
elif [ -x "$R/usr/sbin/gdm3" ] || [ -x "$R/usr/sbin/gdm" ]; then
  mkdir -p "$R/etc/gdm3"
  sed -i 's/^#\? *AutomaticLoginEnable.*/AutomaticLoginEnable = true/; s/^#\? *AutomaticLogin *=.*/AutomaticLogin = '"$USER_NAME"'/' \
    "$R/etc/gdm3/daemon.conf"
  chroot "$R" systemctl enable gdm3 >/dev/null 2>&1 || chroot "$R" systemctl enable gdm >/dev/null 2>&1 || true
else
  # No display manager: autologin on tty1 so the tablet is usable headless.
  mkdir -p "$R/etc/systemd/system/getty@tty1.service.d"
  printf '[Service]\nExecStart=\nExecStart=-/sbin/agetty --autologin %s --noclear %%I $TERM\n' "$USER_NAME" \
    > "$R/etc/systemd/system/getty@tty1.service.d/10-caihong-autologin.conf"
fi

chroot "$R" systemctl set-default graphical.target >/dev/null 2>&1 || true

# --- Pad 2 defaults baked into the image -----------------------------------

# 1) Brightness: after a reboot systemd-backlight could restore the Xfce
#    minimum (409/2047, looks like a black screen). Mask the backlight restore
#    unit and set 70 % (1432/2047) at every boot.
install -d -m 755 "$R/usr/local/sbin"
cat > "$R/usr/local/sbin/brightness-init.sh" <<'EOF'
#!/bin/sh
# Set a usable backlight level at boot (70 % of max).
BL=/sys/class/backlight/ktz8866-backlight
i=0
while [ ! -e "$BL/brightness" ] && [ $i -lt 50 ]; do sleep 0.2; i=$((i+1)); done
[ -e "$BL/brightness" ] || exit 0
max=$(cat "$BL/max_brightness" 2>/dev/null) || exit 0
val=$(( max * 7 / 10 ))
echo "$val" > "$BL/brightness"
f=/var/lib/systemd/backlight/platform-a98000.i2c:backlight:ktz8866-backlight
[ -w "$f" ] && echo "$val" > "$f" || true
exit 0
EOF
chmod 755 "$R/usr/local/sbin/brightness-init.sh"

install -d -m 755 "$R/etc/systemd/system/multi-user.target.wants"
cat > "$R/etc/systemd/system/brightness-init.service" <<'EOF'
[Unit]
Description=Set a usable backlight level at boot (70 %)
After=local-fs.target systemd-udev-trigger.service
Before=display-manager.service

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/brightness-init.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
chmod 644 "$R/etc/systemd/system/brightness-init.service"
ln -sfn ../brightness-init.service \
  "$R/etc/systemd/system/multi-user.target.wants/brightness-init.service"
ln -sfn /dev/null \
  "$R/etc/systemd/system/systemd-backlight@backlight:ktz8866-backlight.service"

# 2) Stable interface names for the in-tree Realtek USB dongles; the built-in
#    ath12k always keeps wlan0 regardless of probe order.
install -d -m 755 "$R/etc/udev/rules.d"
cat > "$R/etc/udev/rules.d/70-rtl8xxxu-name.rules" <<'EOF'
# Give the in-tree rtl8xxxu (RTL8192EU) USB dongle a stable interface name, so
# the built-in ath12k always keeps wlan0 no matter which probes first.
SUBSYSTEM=="net", ACTION=="add", DRIVERS=="rtl8xxxu", NAME="wlanusb"
EOF
cat > "$R/etc/udev/rules.d/70-rtw88-name.rules" <<'EOF'
# Give the in-tree rtw88 USB dongles stable interface names so the built-in
# ath12k always keeps wlan0 regardless of probe order.
SUBSYSTEM=="net", ACTION=="add", DRIVERS=="rtw88_8812au", NAME="wlanac"
SUBSYSTEM=="net", ACTION=="add", DRIVERS=="rtw88_8821au", NAME="wlanac2"
EOF
chmod 644 "$R/etc/udev/rules.d/70-rtl8xxxu-name.rules" \
  "$R/etc/udev/rules.d/70-rtw88-name.rules"

# 3) Tenda U12 (RTL8812AU) and the 8821AU combo: the SuperSpeed path on this
#    tablet's USB3 host is unstable (resets/EPROTO); keep rtw88 USB in USB2.
install -d -m 755 "$R/etc/modprobe.d"
cat > "$R/etc/modprobe.d/rtw88-usb-usb2.conf" <<'EOF'
# Keep rtw88 USB dongles in USB2 high-speed mode: the SuperSpeed path on this
# tablet's USB3 host is unstable (repeated resets / EPROTO).
options rtw88_usb switch_usb_mode=0
EOF
chmod 644 "$R/etc/modprobe.d/rtw88-usb-usb2.conf"

# 4) Wi-Fi powersave off (NetworkManager wifi.powersave = 2 means disabled).
install -d -m 755 "$R/etc/NetworkManager/conf.d"
cat > "$R/etc/NetworkManager/conf.d/20-wifi-powersave-off.conf" <<'EOF'
[connection]
wifi.powersave = 2
EOF
chmod 644 "$R/etc/NetworkManager/conf.d/20-wifi-powersave-off.conf"

# 5) Russian keyboard layout (us,ru) with Alt+Shift toggle.
#    - /etc/default/keyboard for X11/console tools;
#    - Xfce keyboard-layout xfconf channel for the kali user.
install -d -m 755 "$R/etc/default"
cat > "$R/etc/default/keyboard" <<'EOF'
# KEYBOARD CONFIGURATION FILE
XKBMODEL="pc105"
XKBLAYOUT="us,ru"
XKBVARIANT=""
XKBOPTIONS="grp:alt_shift_toggle"
BACKSPACE="guess"
EOF
chmod 644 "$R/etc/default/keyboard"

uid=$(chroot "$R" id -u "$USER_NAME")
gid=$(chroot "$R" id -g "$USER_NAME")
xdir="$R/home/$USER_NAME/.config/xfce4/xfconf/xfce-perchannel-xml"
install -d -m 755 "$xdir"
cat > "$xdir/keyboard-layout.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>

<channel name="keyboard-layout" version="1.0">
  <property name="Default" type="empty">
    <property name="XkbDisable" type="bool" value="false"/>
    <property name="XkbModel" type="string" value="pc105"/>
    <property name="XkbLayout" type="string" value="us,ru"/>
    <property name="XkbVariant" type="string" value=","/>
    <property name="XkbOptions" type="string" value="grp:alt_shift_toggle"/>
  </property>
</channel>
EOF
chmod 644 "$xdir/keyboard-layout.xml"
chown -R "$uid:$gid" "$R/home/$USER_NAME/.config"

echo "kali rootfs hook: user=$USER_NAME autologin=enabled tweaks=brightness,udev,rtw88-usb2,wifi-powersave-off,keyboard-ru"
