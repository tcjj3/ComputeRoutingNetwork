#!/usr/bin/env python3
"""Build a minimal raw UEFI disk image for CRN.

The FAT32 writer is adapted from llm.asm/scripts/mkuefi_img.py at pinned
commit 80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5 (MIT), with all model/chunk
handling removed.

Volume layout:
    \\EFI\\BOOT\\BOOTX64.EFI
    \\CRN\\RUNTIME.ELF
"""
import argparse
import math
import os
import struct
import tempfile

SECTOR = 512
PART_LBA = 2048
SPC = 1                      # 512-byte clusters; keeps the smoke image small
CLUSTER = SECTOR * SPC
RESERVED = 32
NFATS = 2
MIN_FAT32_CLUSTERS = 65525 + 64
EOC = 0x0FFFFFFF
FAT_DATE = ((2026 - 1980) << 9) | (12 << 5) | 15
FAT_TIME = 0


def name83(name: str) -> bytes:
    base, _, ext = name.upper().partition(".")
    if not (1 <= len(base) <= 8 and len(ext) <= 3):
        raise SystemExit(f"not an 8.3 name: {name}")
    return (base.ljust(8) + ext.ljust(3)).encode("ascii")


def dirent(name: bytes, attr: int, clus: int, size: int) -> bytes:
    return struct.pack(
        "<11sBBBHHHHHHHI",
        name, attr, 0, 0, FAT_TIME, FAT_DATE, FAT_DATE,
        (clus >> 16) & 0xFFFF, FAT_TIME, FAT_DATE, clus & 0xFFFF, size,
    )


class Node:
    def __init__(self, name, is_dir, src=None, size=0):
        self.name = name
        self.is_dir = is_dir
        self.src = src
        self.size = size
        self.children = []
        self.clus = 0
        self.nclus = 0
        self.parent = None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--loader", required=True)
    ap.add_argument("--runtime", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    for path in (args.loader, args.runtime):
        if not os.path.isfile(path):
            raise SystemExit(f"missing input: {path}")

    root = Node("", True)
    efi = Node("EFI", True)
    boot = Node("BOOT", True)
    crn = Node("CRN", True)
    loader = Node("BOOTX64.EFI", False, args.loader, os.path.getsize(args.loader))
    runtime = Node("RUNTIME.ELF", False, args.runtime, os.path.getsize(args.runtime))
    root.children = [efi, crn]
    efi.children = [boot]
    boot.children = [loader]
    crn.children = [runtime]

    def link_parents(n):
        for c in n.children:
            c.parent = n
            link_parents(c)
    link_parents(root)

    order = []
    nxt = 2

    def alloc(n):
        nonlocal nxt
        n.nclus = 1 if n.is_dir else max(1, math.ceil(n.size / CLUSTER))
        if n.is_dir and (len(n.children) + 2) * 32 > CLUSTER:
            raise SystemExit(f"directory too large for one cluster: {n.name}")
        n.clus = nxt
        nxt += n.nclus
        order.append(n)
        for c in n.children:
            alloc(c)

    alloc(root)
    used = nxt - 2
    nclusters = max(MIN_FAT32_CLUSTERS, used + 64)
    fat_sectors = math.ceil((nclusters + 2) * 4 / SECTOR)
    data_lba = RESERVED + NFATS * fat_sectors
    part_sectors = data_lba + nclusters * SPC
    disk_sectors = PART_LBA + part_sectors + 2048

    def clus_off(c):
        return (PART_LBA + data_lba + (c - 2) * SPC) * SECTOR

    out_dir = os.path.dirname(os.path.abspath(args.out)) or "."
    fd, tmp = tempfile.mkstemp(prefix=".crn-uefi-", dir=out_dir)
    try:
        with os.fdopen(fd, "w+b") as out:
            out.truncate(disk_sectors * SECTOR)

            # MBR with one EFI System partition, matching the upstream strategy.
            mbr = bytearray(SECTOR)
            struct.pack_into("<B3sB3sII", mbr, 446, 0x00, b"\xFE\xFF\xFF", 0xEF,
                             b"\xFE\xFF\xFF", PART_LBA, part_sectors)
            mbr[510:512] = b"\x55\xAA"
            out.seek(0)
            out.write(mbr)

            # FAT32 BPB / FSInfo.
            bs = bytearray(SECTOR)
            struct.pack_into(
                "<3s8sHBHBHHBHHHII", bs, 0,
                b"\xEB\x58\x90", b"CRNUEFI ", SECTOR, SPC, RESERVED, NFATS,
                0, 0, 0xF8, 0, 63, 255, PART_LBA, part_sectors,
            )
            struct.pack_into(
                "<IHHIHH12sBBBI11s8s", bs, 36,
                fat_sectors, 0, 0, 2, 1, 6, b"\x00" * 12,
                0x80, 0, 0x29, 0x20261215, b"CRN_UEFI   ", b"FAT32   ",
            )
            bs[510:512] = b"\x55\xAA"

            free = nclusters - used
            fsinfo = bytearray(SECTOR)
            struct.pack_into("<I", fsinfo, 0, 0x41615252)
            struct.pack_into("<III", fsinfo, 484, 0x61417272, free, nxt)
            struct.pack_into("<I", fsinfo, 508, 0xAA550000)
            for base in (0, 6):
                out.seek((PART_LBA + base) * SECTOR)
                out.write(bs)
                out.seek((PART_LBA + base + 1) * SECTOR)
                out.write(fsinfo)

            fat = bytearray(fat_sectors * SECTOR)
            struct.pack_into("<II", fat, 0, 0x0FFFFFF8, EOC)
            for n in order:
                for k in range(n.nclus):
                    c = n.clus + k
                    struct.pack_into("<I", fat, c * 4,
                                     EOC if k == n.nclus - 1 else c + 1)
            for i in range(NFATS):
                out.seek((PART_LBA + RESERVED + i * fat_sectors) * SECTOR)
                out.write(fat)

            for n in order:
                if not n.is_dir:
                    continue
                ents = bytearray()
                if n is root:
                    ents += dirent(b"CRN_UEFI   ", 0x08, 0, 0)
                else:
                    pclus = 0 if n.parent is root else n.parent.clus
                    ents += dirent(b".          ", 0x10, n.clus, 0)
                    ents += dirent(b"..         ", 0x10, pclus, 0)
                for c in n.children:
                    ents += dirent(name83(c.name), 0x10 if c.is_dir else 0x20,
                                   c.clus, 0 if c.is_dir else c.size)
                out.seek(clus_off(n.clus))
                out.write(ents)

            for n in order:
                if n.is_dir:
                    continue
                out.seek(clus_off(n.clus))
                with open(n.src, "rb") as src:
                    while True:
                        block = src.read(1 << 20)
                        if not block:
                            break
                        out.write(block)

            out.flush()
            os.fsync(out.fileno())
        os.replace(tmp, args.out)
    except Exception:
        try:
            os.unlink(tmp)
        except FileNotFoundError:
            pass
        raise

    print(f"[mkcrn_uefi_img] {args.out}: {disk_sectors * SECTOR / 2**20:.1f} MiB")
    print("  \\EFI\\BOOT\\BOOTX64.EFI")
    print("  \\CRN\\RUNTIME.ELF")


if __name__ == "__main__":
    main()
