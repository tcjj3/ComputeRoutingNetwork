#!/usr/bin/env python3
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1]

expected = {
    "CRN_BOOTINFO_MAGIC": 0x31544F4F424E5243,
    "CRN_BOOTINFO_VERSION": 1,
    "CRN_BI_MAGIC": 0,
    "CRN_BI_VERSION": 8,
    "CRN_BI_STRUCT_SIZE": 12,
    "CRN_BI_FLAGS": 16,
    "CRN_BI_UEFI_MMAP_PTR": 24,
    "CRN_BI_UEFI_MMAP_SIZE": 32,
    "CRN_BI_UEFI_DESC_SIZE": 40,
    "CRN_BI_UEFI_DESC_VERSION": 48,
    "CRN_BI_RESERVED0": 52,
    "CRN_BI_RSDP": 56,
    "CRN_BI_MODULES_PTR": 64,
    "CRN_BI_MODULES_LEN": 72,
    "CRN_BI_RESERVED1": 76,
    "CRN_BI_FRAMEBUFFER": 80,
    "CRN_BI_SIZEOF": 112,
    "CRN_UEFI_KHDR_MAGIC": 0x31494645554E5243,
    "CRN_UEFI_KHDR_VERSION": 1,
}

expected_extended = {
    **expected,
    "CRN_FB_BASE": 0,
    "CRN_FB_SIZE": 8,
    "CRN_FB_WIDTH": 16,
    "CRN_FB_HEIGHT": 20,
    "CRN_FB_PIXELS_PER_SCANLINE": 24,
    "CRN_FB_FORMAT": 28,
    "CRN_FB_SIZEOF": 32,
    "CRN_MOD_KIND": 0,
    "CRN_MOD_FLAGS": 4,
    "CRN_MOD_BASE": 8,
    "CRN_MOD_LEN": 16,
    "CRN_MOD_SIZEOF": 24,
}


def parse(path: Path, pattern: re.Pattern):
    values = {}
    for line in path.read_text().splitlines():
        m = pattern.match(line)
        if not m:
            continue
        name, raw = m.groups()
        raw = raw.strip()
        if raw.startswith("("):
            continue
        try:
            values[name] = int(raw, 0)
        except ValueError:
            pass
    return values


def check(label, values, wanted):
    bad = []
    for name, want in wanted.items():
        got = values.get(name)
        if got != want:
            bad.append((name, got, want))
    if bad:
        for name, got, want in bad:
            print(f"{label} ABI mismatch: {name}: got={got!r} expected={want:#x}", file=sys.stderr)
        raise SystemExit(1)
    print(f"CRN BootInfo {label} layout: OK")


nasm = parse(
    root / "firmware/baremetal-x86_64/uefi/crn_bootinfo.inc",
    re.compile(r"\s*%define\s+(\w+)\s+([^;]+)"),
)
gas = parse(
    root / "firmware/baremetal-x86_64/uefi/crn_bootinfo_gas.inc",
    re.compile(r"\s*\.set\s+(\w+)\s*,\s*([^/]+)"),
)

check("NASM", nasm, expected_extended)
check("GAS", gas, expected_extended)
