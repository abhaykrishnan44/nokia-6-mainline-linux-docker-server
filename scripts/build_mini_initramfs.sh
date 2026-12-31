#!/usr/bin/env bash
set -euo pipefail

OUT_CPIO_GZ="/scratch/mini_initramfs.cpio.gz"
ROOTFS="/tmp/nokia6_mini"
rm -rf "$ROOTFS"
mkdir -p "$ROOTFS"

mkdir -p "$ROOTFS/etc/apk"
cp /etc/apk/repositories "$ROOTFS/etc/apk/repositories"
cp -a /etc/apk/keys "$ROOTFS/etc/apk/keys"

apk --root "$ROOTFS" --initdb --no-cache add \
  alpine-baselayout \
  busybox \
  busybox-extras \
  dropbear \
  iproute2 \
  e2fsprogs

rm -rf "$ROOTFS/var/cache/apk/"* "$ROOTFS/usr/share/doc/"* "$ROOTFS/usr/share/man/"*

echo "nokia6-linux" > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/shells" <<'EOF'
/bin/sh
/bin/ash
EOF

echo "root:linux" | chroot "$ROOTFS" /bin/busybox chpasswd
mkdir -p "$ROOTFS/root/.ssh" "$ROOTFS/etc/dropbear" "$ROOTFS/var/lib/misc" "$ROOTFS/var/log"
chmod 700 "$ROOTFS/root" "$ROOTFS/root/.ssh"
INCLUDE_SSH_KEY="${INCLUDE_SSH_KEY:-0}"
if [ "$INCLUDE_SSH_KEY" = "1" ] && [ -f /scratch/authorized_keys ]; then
  cp /scratch/authorized_keys "$ROOTFS/root/.ssh/authorized_keys"
  chmod 600 "$ROOTFS/root/.ssh/authorized_keys"
fi
chown -R 0:0 "$ROOTFS/root"

chroot "$ROOTFS" /usr/bin/dropbearkey -t ed25519 -f /etc/dropbear/dropbear_ed25519_host_key
chroot "$ROOTFS" /usr/bin/dropbearkey -t rsa -s 2048 -f /etc/dropbear/dropbear_rsa_host_key

touch "$ROOTFS/var/lib/misc/udhcpd.leases"
cat > "$ROOTFS/etc/udhcpd.conf" <<'EOF'
start 10.42.0.10
end 10.42.0.50
interface usb0
lease_file /var/lib/misc/udhcpd.leases
option subnet 255.255.255.0
option lease 86400
EOF

cat > "$ROOTFS/etc/inittab" <<'EOF'
::sysinit:/etc/init.d/rc.mini
ttyGS0::respawn:/sbin/getty -L 115200 ttyGS0 vt100
tty1::respawn:/sbin/getty 38400 tty1
::ctrlaltdel:/sbin/reboot
::shutdown:/bin/umount -a -r
EOF

mkdir -p "$ROOTFS/etc/init.d"
cat > "$ROOTFS/etc/init.d/rc.mini" <<'EOF'
#!/bin/sh
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
hostname nokia6-linux
syslogd -O /var/log/messages 2>/dev/null || true

ip link set lo up
USB_IF=""
for i in $(seq 1 40); do
  USB_IF=$(ip -o link show 2>/dev/null | awk -F': ' '$2 ~ /^(usb|ncm|eth)[0-9]/ {print $2; exit}')
  [ -n "$USB_IF" ] && break
  sleep 0.1
done
if [ -n "$USB_IF" ]; then
  ip addr flush dev "$USB_IF" 2>/dev/null || true
  ip addr add 10.42.0.2/24 dev "$USB_IF"
  ip link set "$USB_IF" up
  sed -i "s/^interface .*/interface $USB_IF/" /etc/udhcpd.conf
  udhcpd -S /etc/udhcpd.conf 2>/dev/null || true
fi

/usr/sbin/dropbear -E 2>/var/log/dropbear.log
echo "=== Nokia 6 Mainline 7.1.3 Stage-1 Rescue (SSH 10.42.0.2) ==="
EOF
chmod 755 "$ROOTFS/etc/init.d/rc.mini"

cat > "$ROOTFS/init" <<'EOF'
#!/bin/sh
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true
mkdir -p /dev/pts /dev/shm /run /tmp /var/log /mnt/cache /mnt/lower /mnt/rw /mnt/newroot /sys/fs/pstore /sys/kernel/config
mount -t devpts devpts /dev/pts -o gid=5,mode=620,ptmxmode=0666
mount -t tmpfs tmpfs /dev/shm -o mode=1777
mount -t tmpfs tmpfs /run -o mode=0755
mount -t tmpfs tmpfs /tmp -o mode=1777
mount -t configfs none /sys/kernel/config 2>/dev/null || true
mount -t pstore pstore /sys/fs/pstore 2>/dev/null || true

ln -sf /proc/self/fd /dev/fd
ln -sf /proc/self/fd/0 /dev/stdin
ln -sf /proc/self/fd/1 /dev/stdout
ln -sf /proc/self/fd/2 /dev/stderr

UDC=""
for i in $(seq 1 50); do
  UDC=$(ls /sys/class/udc 2>/dev/null | head -n 1)
  [ -n "$UDC" ] && break
  sleep 0.1
done

if [ -n "$UDC" ] && [ -d /sys/kernel/config/usb_gadget ]; then
  G=/sys/kernel/config/usb_gadget/g1
  mkdir -p "$G/strings/0x409" "$G/configs/c.1/strings/0x409"
  echo 0x1d6b > "$G/idVendor"
  echo 0x0104 > "$G/idProduct"
  echo 0x0100 > "$G/bcdDevice"
  echo 0x0200 > "$G/bcdUSB"
  echo "nokia6-ple-01" > "$G/strings/0x409/serialnumber"
  echo "Nokia-PLE" > "$G/strings/0x409/manufacturer"
  echo "Nokia 6 Mainline Linux 7.1.3" > "$G/strings/0x409/product"
  echo 500 > "$G/configs/c.1/MaxPower"
  echo "NCM+ACM" > "$G/configs/c.1/strings/0x409/configuration"

  mkdir -p "$G/functions/ncm.usb0"
  echo "02:6e:06:00:00:01" > "$G/functions/ncm.usb0/host_addr" 2>/dev/null || true
  echo "02:6e:06:00:00:02" > "$G/functions/ncm.usb0/dev_addr" 2>/dev/null || true
  ln -sf "$G/functions/ncm.usb0" "$G/configs/c.1/"

  mkdir -p "$G/functions/acm.gs0"
  ln -sf "$G/functions/acm.gs0" "$G/configs/c.1/"

  echo "$UDC" > "$G/UDC" 2>/dev/null || true
fi

# Wait for internal eMMC cache partition (PARTNAME=cache / mmcblk0p61)
CACHE_DEV=""
for i in $(seq 1 50); do
  for p in /sys/block/mmcblk0/mmcblk0p*; do
    [ -r "$p/uevent" ] || continue
    if grep -q "^PARTNAME=cache$" "$p/uevent"; then
      CACHE_DEV="/dev/$(basename "$p")"
      break
    fi
  done
  [ -n "$CACHE_DEV" ] && [ -b "$CACHE_DEV" ] && break
  sleep 0.1
done
[ -z "$CACHE_DEV" ] && [ -b /dev/mmcblk0p61 ] && CACHE_DEV="/dev/mmcblk0p61"

if [ -n "$CACHE_DEV" ]; then
  mount -t ext4 -o ro "$CACHE_DEV" /mnt/cache 2>/dev/null || mount -t ext4 "$CACHE_DEV" /mnt/cache 2>/dev/null || true
fi

if [ -f /mnt/cache/alpine-docker.sqfs ] && [ ! -f /mnt/cache/.skip_sqfs ]; then
  mount -o remount,rw /mnt/cache 2>/dev/null || true
  if mount -t squashfs -o ro,loop /mnt/cache/alpine-docker.sqfs /mnt/lower 2>/dev/null; then
    mount -t tmpfs -o size=2G,mode=0755 tmpfs /mnt/rw
    mkdir -p /mnt/rw/upper /mnt/rw/work
    if mount -t overlay overlay -o lowerdir=/mnt/lower,upperdir=/mnt/rw/upper,workdir=/mnt/rw/work /mnt/newroot && [ -x /mnt/newroot/etc/init.d/stage2_init ]; then
      mkdir -p /mnt/newroot/mnt/cache /mnt/newroot/dev /mnt/newroot/proc /mnt/newroot/sys
      mount --move /mnt/cache /mnt/newroot/mnt/cache
      umount /dev/pts 2>/dev/null || true
      umount /dev/shm 2>/dev/null || true
      umount /run 2>/dev/null || true
      umount /tmp 2>/dev/null || true
      umount /sys/kernel/config 2>/dev/null || true
      umount /sys/fs/pstore 2>/dev/null || true
      mount --move /dev /mnt/newroot/dev
      mount --move /proc /mnt/newroot/proc
      mount --move /sys /mnt/newroot/sys
      exec /bin/busybox switch_root /mnt/newroot /etc/init.d/stage2_init
    fi
  fi
fi

# Rescue fallback: ensure backlight is visible
for bl in /sys/class/backlight/*; do
  [ -d "$bl" ] || continue
  max=$(cat "$bl/max_brightness" 2>/dev/null || echo 0)
  [ "$max" -gt 0 ] && echo $((max / 2)) > "$bl/brightness" 2>/dev/null || true
done

exec /bin/busybox init
EOF
chmod 755 "$ROOTFS/init"

(cd "$ROOTFS" && find . -print0 | cpio --null -ov --format=newc 2>/dev/null | gzip -9 > "$OUT_CPIO_GZ")
ls -lh "$OUT_CPIO_GZ"
