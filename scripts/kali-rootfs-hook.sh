#!/usr/bin/env bash
# Runs inside the Kali rootfs chroot (ROOTFS_HOOK contract of pad2-os):
# create the desktop user, grant sudo, enable autologin and a graphical target.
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
echo "kali rootfs hook: user=$USER_NAME autologin=enabled"
