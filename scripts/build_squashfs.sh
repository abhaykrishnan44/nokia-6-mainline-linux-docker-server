#!/usr/bin/env bash
set -euo pipefail

OUT_SQFS="/scratch/alpine-docker.sqfs"
ROOTFS="/tmp/nokia6_sqfs"
rm -rf "$ROOTFS"
mkdir -p "$ROOTFS"

mkdir -p "$ROOTFS/etc/apk"
cp /etc/apk/repositories "$ROOTFS/etc/apk/repositories"
cp -a /etc/apk/keys "$ROOTFS/etc/apk/keys"

apk --root "$ROOTFS" --initdb --no-cache add \
  alpine-baselayout \
  alpine-release \
  busybox \
  busybox-extras \
  docker-engine \
  docker-cli \
  containerd \
  runc \
  iptables \
  ip6tables \
  e2fsprogs \
  losetup \
  mount \
  umount \
  findmnt \
  lsblk \
  blkid \
  iproute2 \
  wpa_supplicant \
  iw \
  wireless-regdb \
  libdrm \
  openssh-server \
  openssh-client \
  bash \
  curl \
  ca-certificates \
  nano \
  procps \
  tini \
  tzdata

DEFAULT_TZ="${DEFAULT_TZ:-UTC}"
mkdir -p /tmp/zi_keep/Etc
[ -e "$ROOTFS/usr/share/zoneinfo/UTC" ] && cp -a "$ROOTFS/usr/share/zoneinfo/UTC" /tmp/zi_keep/
[ -e "$ROOTFS/usr/share/zoneinfo/Etc/UTC" ] && cp -a "$ROOTFS/usr/share/zoneinfo/Etc/UTC" /tmp/zi_keep/Etc/
if [ "$DEFAULT_TZ" != "UTC" ] && [ -e "$ROOTFS/usr/share/zoneinfo/$DEFAULT_TZ" ]; then
  mkdir -p "/tmp/zi_keep/$(dirname "$DEFAULT_TZ")"
  cp -a "$ROOTFS/usr/share/zoneinfo/$DEFAULT_TZ" "/tmp/zi_keep/$DEFAULT_TZ"
fi
rm -rf "$ROOTFS/usr/share/zoneinfo/"*
cp -a /tmp/zi_keep/* "$ROOTFS/usr/share/zoneinfo/"
rm -rf /tmp/zi_keep

if [ -e "$ROOTFS/usr/share/zoneinfo/$DEFAULT_TZ" ]; then
  cp "$ROOTFS/usr/share/zoneinfo/$DEFAULT_TZ" "$ROOTFS/etc/localtime"
fi
echo "$DEFAULT_TZ" > "$ROOTFS/etc/timezone"
echo "$DEFAULT_TZ" > "$ROOTFS/etc/TZ"
echo "export TZ=$DEFAULT_TZ" > "$ROOTFS/etc/profile"
ln -sf /etc/ssl/certs/ca-certificates.crt "$ROOTFS/etc/ssl/cert.pem"

rm -rf "$ROOTFS/var/cache/apk/"* "$ROOTFS/usr/share/doc/"* "$ROOTFS/usr/share/man/"*

echo "nokia6-linux" > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/hosts" <<'EOF'
127.0.0.1 localhost nokia6-linux
::1 localhost nokia6-linux
EOF
cat > "$ROOTFS/etc/resolv.conf" <<'EOF'
nameserver 1.1.1.1
nameserver 8.8.8.8
EOF
cat > "$ROOTFS/etc/shells" <<'EOF'
/bin/sh
/bin/ash
/bin/bash
EOF

echo "root:linux" | chroot "$ROOTFS" /bin/busybox chpasswd
mkdir -p "$ROOTFS/root/.ssh" "$ROOTFS/var/lib/misc" "$ROOTFS/var/log" "$ROOTFS/mnt/cache" "$ROOTFS/mnt/data"
chmod 700 "$ROOTFS/root" "$ROOTFS/root/.ssh"
INCLUDE_SSH_KEY="${INCLUDE_SSH_KEY:-0}"
if [ "$INCLUDE_SSH_KEY" = "1" ] && [ -f /scratch/authorized_keys ]; then
  cp /scratch/authorized_keys "$ROOTFS/root/.ssh/authorized_keys"
  chmod 600 "$ROOTFS/root/.ssh/authorized_keys"
fi
chown -R 0:0 "$ROOTFS/root"

chroot "$ROOTFS" /usr/bin/ssh-keygen -A
sed -i 's/^#*PermitRootLogin.*/PermitRootLogin yes/' "$ROOTFS/etc/ssh/sshd_config"
sed -i 's/^#*PasswordAuthentication.*/PasswordAuthentication yes/' "$ROOTFS/etc/ssh/sshd_config"

mkdir -p "$ROOTFS/etc/docker"
cat > "$ROOTFS/etc/docker/daemon.json" <<'EOF'
{
  "storage-driver": "overlay2",
  "iptables": true,
  "ip-forward": true,
  "log-driver": "json-file",
  "log-opts": {
    "max-size": "1m",
    "max-file": "2"
  }
}
EOF

touch "$ROOTFS/var/lib/misc/udhcpd.leases"
cat > "$ROOTFS/etc/udhcpd.conf" <<'EOF'
start 10.42.0.10
end 10.42.0.50
interface usb0
lease_file /var/lib/misc/udhcpd.leases
option subnet 255.255.255.0
option lease 86400
EOF

# Optional vendor firmware bundling (disabled by default for public/clean builds).
# When INCLUDE_FW=0, place your own extracted WCNSS & Adreno 505 blobs under /mnt/data/firmware/
# and rc.boot will copy them into /lib/firmware/ automatically at boot.
INCLUDE_FW="${INCLUDE_FW:-0}"
mkdir -p "$ROOTFS/lib/firmware/wlan/prima" "$ROOTFS/lib/firmware/qcom"
if [ "$INCLUDE_FW" = "1" ] && [ -d /fw ]; then
  [ -d /fw/modem ] && cp -a /fw/modem/wcnss.* "$ROOTFS/lib/firmware/" 2>/dev/null || true
  [ -f /fw/wlan/prima/WCNSS_qcom_wlan_nv.bin ] && cp -a /fw/wlan/prima/WCNSS_qcom_wlan_nv.bin "$ROOTFS/lib/firmware/wlan/prima/"
  [ -f /fw/wlan/prima/WCNSS_cfg.dat ] && cp -a /fw/wlan/prima/WCNSS_cfg.dat "$ROOTFS/lib/firmware/wlan/prima/"
  if [ -d /fw/gpu ]; then
    cp -a /fw/gpu/a530_pfp.fw /fw/gpu/a530_pm4.fw /fw/gpu/a506_zap.* "$ROOTFS/lib/firmware/qcom/" 2>/dev/null || true
  fi
fi

# Install dashboard + helpers
cp /scratch/nokia6_display "$ROOTFS/usr/bin/nokia6_display"
cp /scratch/reboot-bootloader "$ROOTFS/usr/bin/reboot-bootloader"
cp /scratch/scripts/nokia6-update-ctr "$ROOTFS/usr/bin/nokia6-update-ctr"
chmod 755 "$ROOTFS/usr/bin/nokia6_display" "$ROOTFS/usr/bin/reboot-bootloader" "$ROOTFS/usr/bin/nokia6-update-ctr"

cat > "$ROOTFS/etc/inittab" <<'EOF'
::sysinit:/etc/init.d/rc.boot
ttyGS0::respawn:/sbin/getty -L 115200 ttyGS0 vt100
tty1::respawn:/sbin/getty 38400 tty1
::ctrlaltdel:/sbin/reboot
::shutdown:/bin/umount -a -r
EOF

mkdir -p "$ROOTFS/etc/init.d"
cat > "$ROOTFS/etc/init.d/stage2_init" <<'EOF'
#!/bin/sh
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export TZ="$(cat /etc/timezone 2>/dev/null || echo UTC)"

mkdir -p /dev/pts /dev/shm /dev/mqueue /run /tmp /var/log /sys/kernel/config /sys/kernel/debug /sys/fs/pstore
mount -t devpts devpts /dev/pts -o gid=5,mode=620,ptmxmode=0666
mount -t tmpfs tmpfs /dev/shm -o mode=1777
mount -t tmpfs tmpfs /run -o mode=0755,size=1536M
mount -t tmpfs tmpfs /tmp -o mode=1777
mount -t mqueue none /dev/mqueue 2>/dev/null || true
mount -t configfs none /sys/kernel/config 2>/dev/null || true
mount -t debugfs none /sys/kernel/debug 2>/dev/null || true
mount -t pstore pstore /sys/fs/pstore 2>/dev/null || true

ln -sf /proc/self/fd /dev/fd
ln -sf /proc/self/fd/0 /dev/stdin
ln -sf /proc/self/fd/1 /dev/stdout
ln -sf /proc/self/fd/2 /dev/stderr

exec /bin/busybox init
EOF
chmod 755 "$ROOTFS/etc/init.d/stage2_init"

cat > "$ROOTFS/etc/init.d/rc.boot" <<'EOF'
#!/bin/sh
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export TZ="$(cat /etc/timezone 2>/dev/null || echo UTC)"

hostname nokia6-linux
mount -o remount,noatime,nodiratime,commit=60 /mnt/cache 2>/dev/null || true
syslogd -O /var/log/messages -s 64 -b 1 -l 5 2>/dev/null || true

echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true
echo 1 > /proc/sys/net/ipv4/conf/all/route_localnet 2>/dev/null || true

if [ -d /proc/sys/fs/binfmt_misc ]; then
  mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc 2>/dev/null || true
fi

# Mount native cgroups v2 hierarchy for Docker / containerd / runc
mkdir -p /sys/fs/cgroup
mount -t cgroup2 -o nsdelegate,memory_recursiveprot cgroup2 /sys/fs/cgroup 2>/dev/null || \
  mount -t cgroup2 cgroup2 /sys/fs/cgroup 2>/dev/null || true

# Load user-supplied vendor firmware from /mnt/data/firmware if present
if [ -d /mnt/data/firmware ]; then
  cp -rn /mnt/data/firmware/* /lib/firmware/ 2>/dev/null || true
fi

# Start WCNSS remoteproc & bring up wlan0 with stable deterministic MAC
(
  for r in /sys/class/remoteproc/*; do
    [ -e "$r/name" ] || continue
    if [ "$(cat "$r/name")" = "a204000.remoteproc" ] && [ "$(cat "$r/state")" != "running" ]; then
      echo start > "$r/state" 2>/var/log/wcnss.log || true
    fi
  done
  for i in $(seq 1 40); do
    if ip link show wlan0 >/dev/null 2>&1; then
      MAC="02:6e:06:12:34:56"
      [ -r /mnt/cache/wlan_mac ] && MAC=$(tr -d '\r\n ' </mnt/cache/wlan_mac)
      ip link set dev wlan0 address "$MAC" 2>/dev/null || true
      [ -f /mnt/cache/wifi_disabled ] || ip link set wlan0 up 2>/dev/null || true
      break
    fi
    sleep 0.5
  done
) </dev/null >/dev/null 2>&1 &

# Bring up loopback and USB Ethernet (usb0 -> 10.42.0.2/24)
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

# Mount dedicated Linux storage (internal eMMC PARTNAME=userdata -> /mnt/data)
mkdir -p /mnt/data /var/lib/docker /run/containerd /tmp/docker-tmp
DATA_DEV=""
for p in /sys/block/mmcblk0/mmcblk0p*; do
  [ -r "$p/uevent" ] || continue
  if grep -q "^PARTNAME=userdata$" "$p/uevent"; then
    DATA_DEV="/dev/$(basename "$p")"
    break
  fi
done
[ -z "$DATA_DEV" ] && [ -b /dev/mmcblk0p63 ] && DATA_DEV="/dev/mmcblk0p63"

if [ -n "$DATA_DEV" ] && mount -t ext4 -o rw,noatime,nodiratime,commit=60 "$DATA_DEV" /mnt/data 2>/dev/null; then
  mkdir -p /mnt/data/docker /mnt/data/docker-tmp /mnt/data/homeassistant /mnt/data/ssh
  mount --bind /mnt/data/docker /var/lib/docker
  # Persist SSH host keys across squashfs rebuilds
  if ls /mnt/data/ssh/ssh_host_*_key >/dev/null 2>&1; then
    cp -a /mnt/data/ssh/ssh_host_* /etc/ssh/ 2>/dev/null || true
    chmod 600 /etc/ssh/ssh_host_*_key 2>/dev/null || true
  else
    cp -a /etc/ssh/ssh_host_* /mnt/data/ssh/ 2>/dev/null || true
    chmod 600 /mnt/data/ssh/ssh_host_*_key 2>/dev/null || true
  fi
else
  mkdir -p /mnt/cache/homeassistant
fi

# Optional microSD auto-mount at /mnt/sd (keeps /var/lib/docker on internal eMMC mmcblk0p63)
if [ -b /dev/mmcblk1p1 ]; then
  mkdir -p /mnt/sd
  mount -o rw,noatime,nodiratime /dev/mmcblk1p1 /mnt/sd 2>/dev/null || true
fi

# Start OpenSSH after persistent host keys are restored
/usr/sbin/sshd

# Start DRM + Web Dashboard right away (clears fbcon login screen)
/usr/bin/nokia6_display </dev/null >/var/log/nokia6_display.log 2>&1 &

# Auto-sync clock once internet/Wi-Fi comes up
(
  for i in $(seq 1 120); do
    if ntpd -n -q -p time.cloudflare.com -p time.google.com -p pool.ntp.org >/dev/null 2>&1; then
      touch /tmp/.ntp_synced
      break
    fi
    sleep 5
  done
  exec ntpd -p time.cloudflare.com -p time.google.com -p pool.ntp.org >/dev/null 2>&1
) </dev/null >/dev/null 2>&1 &

# Start containerd and dockerd on persistent /var/lib/docker (/mnt/data/docker)
if mountpoint -q /var/lib/docker; then
  /usr/bin/containerd --log-level warn >/dev/null 2>/var/log/containerd.log 2>&1 &
  for i in $(seq 1 50); do
    [ -S /run/containerd/containerd.sock ] && break
    sleep 0.2
  done
  DOCKER_TMPDIR=/mnt/data/docker-tmp /usr/bin/dockerd --log-level=warn --containerd=/run/containerd/containerd.sock >/dev/null 2>/var/log/dockerd.log 2>&1 &
fi
EOF
chmod 755 "$ROOTFS/etc/init.d/rc.boot"

rm -f "$OUT_SQFS"
mksquashfs "$ROOTFS" "$OUT_SQFS" -comp xz -b 262144 -noappend
ls -lh "$OUT_SQFS"
