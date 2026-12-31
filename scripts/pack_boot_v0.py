#!/usr/bin/env python3
"""Pack Android boot.img v0 for HMD Nokia 6 (PLE / D1C, MSM8937).

Matches pupsichroms/android_device_nokia_PLE/lineage-23.2/BoardConfig.mk:
  BOARD_BOOT_HEADER_VERSION := 0
  BOARD_KERNEL_BASE := 0x80000000
  BOARD_KERNEL_PAGESIZE := 2048
  --kernel_offset 0x00008000 --ramdisk_offset 0x04000000 --tags_offset 0x00000100
  BOARD_BOOTIMAGE_PARTITION_SIZE := 67108864 (64 MiB)
"""
import hashlib
import struct
import sys


def pad(data: bytes, page_size: int = 2048) -> bytes:
    rem = len(data) % page_size
    return data + (b"\x00" * (page_size - rem) if rem else b"")


def main() -> None:
    if len(sys.argv) != 4:
        print(f"Usage: {sys.argv[0]} <Image.gz-dtb> <initramfs.cpio.gz> <out_boot.img>")
        sys.exit(1)

    kernel = open(sys.argv[1], "rb").read()
    ramdisk = open(sys.argv[2], "rb").read()
    out_path = sys.argv[3]

    page_size = 2048
    base = 0x80000000
    kernel_addr = base + 0x00008000
    ramdisk_addr = base + 0x04000000
    second_addr = 0x0
    tags_addr = base + 0x00000100
    header_version = 0
    os_version = 0
    name = b""

    cmdline = (
        "console=tty0 console=ttyMSM0,115200n8 "
        "earlycon=msm_hsl_uart,0x78b0000 "
        "androidboot.hardware=qcom "
        "lpm_levels.sleep_disabled=1 "
        "loglevel=7 ignore_loglevel "
        "clk_ignore_unused pd_ignore_unused "
        "rdinit=/init"
    ).encode("ascii")
    assert len(cmdline) < 512, f"cmdline too long: {len(cmdline)}"

    sha = hashlib.sha1()
    sha.update(kernel)
    sha.update(struct.pack("<I", len(kernel)))
    sha.update(ramdisk)
    sha.update(struct.pack("<I", len(ramdisk)))
    sha.update(b"")
    sha.update(struct.pack("<I", 0))
    boot_id = sha.digest().ljust(32, b"\x00")

    hdr = struct.pack(
        "<8s10I16s512s32s1024s",
        b"ANDROID!",
        len(kernel),
        kernel_addr,
        len(ramdisk),
        ramdisk_addr,
        0,
        second_addr,
        tags_addr,
        page_size,
        header_version,
        os_version,
        name,
        cmdline,
        boot_id,
        b"",
    )
    assert len(hdr) == 1632, len(hdr)

    img = pad(hdr, page_size) + pad(kernel, page_size) + pad(ramdisk, page_size)
    max_boot_size = 64 * 1024 * 1024
    print(f"kernel={len(kernel)} bytes ({len(kernel)/(1024*1024):.2f} MiB), ramdisk={len(ramdisk)} bytes ({len(ramdisk)/(1024*1024):.2f} MiB)")
    print(f"total boot.img={len(img)} bytes ({len(img)/(1024*1024):.2f} MiB) / max=64.00 MiB")
    if len(img) > max_boot_size:
        raise RuntimeError(f"boot.img exceeds 64 MiB partition! ({len(img)} > {max_boot_size})")

    with open(out_path, "wb") as f:
        f.write(img)
    print(f"Wrote {out_path}")


if __name__ == "__main__":
    main()
