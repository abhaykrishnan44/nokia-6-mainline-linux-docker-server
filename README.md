# Nokia 6 (2017) — Mainline Linux 7.1.3 Docker Server

Run **mainline Linux `7.1.3`** with **native display (`msm` DRM + ILI7807E `1080×1920`)**, **Adreno 505 GPU**, **dual-band Wi-Fi (`wcn36xx` / WCN3660B)**, **ILI2121X touchscreen with double-tap-to-wake (DT2W)**, **`50–66%` USB input-current charge limit**, **native cgroups v2**, and **Docker `26.1.5`** on a **Nokia 6 (2017, codename `PLE` / `D1C`, Snapdragon 430 `MSM8937`)**.

Sibling projects:
- [poco-f1-mainline-linux-docker-server](https://github.com/abhaykrishnan44/poco-f1-mainline-linux-docker-server)
- [samsung-A23-mainline-linux-docker-server](https://github.com/abhaykrishnan44/samsung-A23-mainline-linux-docker-server)

---

## Hardware Status

| Subsystem | Status | Notes |
| --- | --- | --- |
| Kernel | Working | `Linux 7.1.3-nokia6-mainline+`, `msm89x7-mainline/linux` (`msm89x7/7.1.3`) + custom `msm8937-nokia-ple.dts`, `schedutil` default CPU governor |
| Display | Working | Native `msm` DRM/KMS + `nokia,nd1-ili7807e` (`1080×1920` 1:1 square pixels) on `/dev/dri/card0` |
| Backlight | Working | `pmi8950_wled` (`/sys/class/backlight/backlight`, sleep/wake control) |
| Touchscreen | Working | `ilitek,ili2121x` (patched `ili210x.c`, 10-point multitouch, **double-tap-to-wake**) |
| GPU | Working | Adreno 505 (`1c00000.gpu`), `/dev/dri/renderD128`, `simple_ondemand` (`19.2–450 MHz`), runtime-suspended when idle *(requires user-extracted `a530_*.fw` / `a506_zap.*`)* |
| Wi-Fi | Working | `wcn36xx` (`qcom,wcn3660b`, 48 MHz XO), 2.4 & 5 GHz `HT20/HT40` *(requires user-extracted `wcnss.*` & `WCNSS_*` firmware)* |
| Battery / Charge Limit | Working | `qcom-battery` + `qcom-smbchg-usb` (PMI8950), automatic **`50–66%` hysteresis** (`input_current_limit=100000` µA at `>= 66%`, `1500000` µA at `<= 50%`), reboot-safe |
| USB Networking | Working | ChipIdea `ci_hdrc.0` USB NCM + ACM gadget (`10.42.0.2/24`, DHCP via `udhcpd`) |
| Storage | Working | eMMC `cache` (`mmcblk0p61`, Alpine squashfs) + `userdata` (`mmcblk0p63`, `22.2 GB` `/mnt/data` & `/var/lib/docker`), optional `/mnt/sd` auto-mount |
| Docker & cgroups | Working | Native **cgroups v2**, Docker `26.1.5` (`overlay2`), `DOCKER_TMPDIR=/mnt/data/docker-tmp` (tested with **Home Assistant** + **Kavita** running simultaneously) |
| Hardware Keys | Working | Power (`pm8941_pwrkey`), Volume Up (`pm8937_resin`), Volume Down (`gpio91`) |
| Audio / Cellular / BT | Not configured | Omitted for low-power headless/server operation |

---

## Warnings & Disclaimer (Read Before Flashing!)

> [!CAUTION]
> **Brick & Data-Loss Risk — Use at Your Own Risk.**
> Unlocking the bootloader and flashing `boot` (`mmcblk0p24`), `cache` (`mmcblk0p61`), or formatting `userdata` (`mmcblk0p63`) carries a real risk of **bootloops, soft-bricking, or permanent data loss** if interrupted or flashed on the wrong device.

- **Tested hardware:** **Nokia 6 (2017, `PLE` / `D1C`)** with an **unlocked bootloader** only.
- **Mandatory off-device backup:** Back up your stock `64 MiB` `boot` partition (`stock_boot.img`) and extract your own modem/Wi-Fi/GPU firmware **off the device** before flashing.
- **24/7 battery safety:** Even with the `50–66%` input current limit, keep the device on a cool, non-flammable surface and inspect regularly for battery swelling.
- **Security:** Default SSH (`root` / `linux`) and Web UI (`admin` / `1234`) credentials are for initial setup only. Change both immediately after first login and do not expose port `80`/`8080` directly to the public internet.
- **No warranty:** Provided **"as is"** without warranty of any kind.

---

## Downloads (GitHub Releases)

Each release provides **clean, secret-free, proprietary-firmware-free** assets:

- **`nokia-6-mainline-linux-docker-server-<tag>-boot.img`** — Mainline `7.1.3` Android v0 boot image (`Image.gz` + `msm8937-nokia-ple.dtb` + Stage-1 USB NCM rescue/switch_root initramfs, no SSH keys)
- **`nokia-6-mainline-linux-docker-server-<tag>-alpine-docker.sqfs`** — Alpine v3.20 + Docker `26.1.5` + `nokia6_display` + `nokia6-update-ctr` + `reboot-bootloader` (**no `authorized_keys`, no vendor firmware**)
- **`nokia6_display-arm64`** — Standalone prebuilt DRM + Web dashboard binary
- **`reboot-bootloader-arm64`** — Static `aarch64` helper to reboot directly into fastboot
- **`SHA256SUMS.txt`** — SHA-256 checksums for every release asset

---

## Quick Install (`fastboot` + USB SSH)

1. **Back up stock `boot` & extract your own device firmware** (see [Firmware Extraction](#firmware-extraction-from-your-own-phone) below) before flashing.
2. Enter **fastboot / Download Mode** (plug in USB and hold **Volume Down** while powering on), then flash the mainline boot image:
   ```bash
   fastboot flash boot nokia-6-mainline-linux-docker-server-v1.0.0-boot.img
   fastboot reboot
   ```
3. On first boot (without `alpine-docker.sqfs` yet), the phone enters **Stage-1 USB NCM rescue** at **`10.42.0.2`**. Push the rootfs squashfs to `cache` (`mmcblk0p61`):
   ```bash
   ssh root@10.42.0.2 'mount -t ext4 /dev/mmcblk0p61 /mnt/cache || mount -o remount,rw /mnt/cache'
   cat nokia-6-mainline-linux-docker-server-v1.0.0-alpine-docker.sqfs | \
     ssh root@10.42.0.2 'cat > /mnt/cache/alpine-docker.sqfs && sync && sha256sum /mnt/cache/alpine-docker.sqfs'
   ```
4. *(First time only, if `userdata` is not ext4 yet)* Format `mmcblk0p63` (`userdata` — **wipes all Android user data!**):
   ```bash
   ssh root@10.42.0.2 'mkfs.ext4 -L userdata /dev/mmcblk0p63'
   ```
5. Copy your own extracted WCNSS & Adreno 505 firmware into `/mnt/data/firmware/` (see below), then reboot:
   ```bash
   ssh root@10.42.0.2 'sync && reboot -f'
   ```

---

## Firmware Extraction (From Your Own Phone)

This repository and its releases **do not** redistribute Qualcomm/Nokia proprietary firmware. Extract these files read-only from your own Nokia 6 partitions before formatting `userdata`:

- From `mmcblk0p8` (`modem`, `vfat`): `wcnss.{b00,b01,b02,b04,b06,b09,b10,b11,b12,mdt}` → `/mnt/data/firmware/`
- From `mmcblk0p40` (`persist`, `ext4`) / `mmcblk0p60` (`system`): `WCNSS_qcom_wlan_nv.bin`, `WCNSS_cfg.dat` → `/mnt/data/firmware/wlan/prima/`
- From `mmcblk0p60` (`system/vendor/firmware/`): `a530_pfp.fw`, `a530_pm4.fw`, `a506_zap.{b00,b01,b02,elf,mdt}` → `/mnt/data/firmware/qcom/`

At boot, `rc.boot` automatically copies everything under `/mnt/data/firmware/` into `/lib/firmware/` before starting `a204000.remoteproc` (`wcn36xx`) and Adreno 505.

---

## First Login & Security

| Service | URL / Address | Default User | Default Password |
| --- | --- | --- | --- |
| **SSH (USB / LAN)** | `ssh root@10.42.0.2` (port `22`) | `root` | `linux` |
| **Web UI Dashboard** | `http://10.42.0.2/` (alt `:8080`, or `http://<lan-ip>/`) | `admin` | `1234` |

> **Change both default passwords immediately after your first login:**
> - **SSH**: run `passwd` (and optionally install your SSH key in `/root/.ssh/authorized_keys`)
> - **Web UI**: change it under **2 Stats → Change Password** (salted SHA-256 hash saved in `/mnt/data/web_auth.conf`)
>
> SSH host keys persist automatically in `/mnt/data/ssh/` across squashfs rebuilds.

### Built-in Touch & Web Dashboard (`nokia6_display`)
Single-binary C dashboard serving **both** the native **`1080×1920`** DRM touchscreen (1:1 square pixels, no scaling distortion, DT2W) and the browser Web UI on `:80` (alt `:8080`):
- **1 Wi-Fi:** scan, connect, disconnect, saved-network auto-connect, Wi-Fi ON/OFF toggle with USB LAN failover
- **2 Stats:** live `50–66%` charge limiter telemetry (`%d%% LIM`, `qcom-smbchg-usb` `input_current_limit`), `schedutil` CPU governor & Adreno 505 runtime state, storage/RAM, 2×16 thermal sensor grid, dynamic **`Services:`** pills (only lists installed containers with published ports + `Web :80`), NTP sync, Change Password
- **3 Docker:** Docker engine info, live animated **`Action:`** progress bar (`[NN%]` streaming + elapsed timer + `900 ms` polling while busy), Start/Stop/Restart, image deletion
- **4 Containers:** per-container cards (Home Assistant, Kavita, etc.) with quick-open links, **Update** (via `nokia6-update-ctr` with live progress bar and automatic rollback on failure), Start/Stop/Restart

*(Sample screenshots below use sanitized placeholder data — `HomeWiFi`, `UTC`, and RFC 5737 address `192.0.2.10`.)*

### Login & Quick-Launch
![Web Dashboard Login](docs/images/webui-login.png)

### 1 Wi-Fi
![Web Dashboard Wi-Fi Tab](docs/images/webui-wifi.png)

### 2 Stats, Charge Limit & Thermals
![Web Dashboard Stats Tab](docs/images/webui-stats.png)

### 3 Docker (with live update progress bar)
![Web Dashboard Docker Tab](docs/images/webui-docker.png)

### 4 Containers
![Web Dashboard Containers Tab](docs/images/webui-containers.png)

---

## Rollback

- **Rescue shell:** create `/mnt/cache/.skip_sqfs` to stop at the Stage-1 USB SSH rescue shell (`10.42.0.2`).
- **Return to fastboot hands-free:** run `reboot-bootloader` over SSH.
- **Restore stock Android:**
  ```bash
  fastboot flash boot stock_boot.img
  fastboot reboot
  ```

---

## Building from Source

Apply the kernel port to [`msm89x7-mainline/linux`](https://github.com/msm89x7-mainline/linux) (`msm89x7/7.1.3`):
- `patches/msm8937-nokia-ple.dts` → `arch/arm64/boot/dts/qcom/msm8937-nokia-ple.dts`
- `patches/nokia6-7.1.3-tracked.patch` → `git apply` (adds `ILI2121X` support to `drivers/input/touchscreen/ili210x.c` and wires the DTB into `arch/arm64/boot/dts/qcom/Makefile`)
- `nokia6-7.1.config` → kernel config fragment (`schedutil`, built-in USB NCM/ChipIdea 28nm PHY, `wcn36xx`, `ili210x`, `nokia,nd1-ili7807e`, Docker/netfilter `=y`)

Build **clean public** userspace artifacts (`linux/arm64` Alpine v3.20 container, **no keys, no firmware**):
```bash
INCLUDE_SSH_KEY=0 bash scripts/build_mini_initramfs.sh
INCLUDE_SSH_KEY=0 INCLUDE_FW=0 DEFAULT_TZ=UTC bash scripts/build_squashfs.sh
```
For personal builds with your own `authorized_keys` and extracted firmware under `/fw`, pass `INCLUDE_SSH_KEY=1` and `INCLUDE_FW=1`.

Pack the Android v0 boot image (`base=0x80000000`, `pagesize=2048`):
```bash
cat out_kernel/arch/arm64/boot/Image.gz \
    out_kernel/arch/arm64/boot/dts/qcom/msm8937-nokia-ple.dtb \
    > Image.gz-dtb
python3 scripts/pack_boot_v0.py \
  Image.gz-dtb \
  mini_initramfs.cpio.gz \
  nokia-6-mainline-linux-docker-server-v1.0.0-boot.img
```

---

## License & Credits

Kernel patches, device tree, dashboard, and build scripts are licensed under **GPL-2.0-only** ([LICENSE](LICENSE)). See [CREDITS.md](CREDITS.md) for upstream credits.
