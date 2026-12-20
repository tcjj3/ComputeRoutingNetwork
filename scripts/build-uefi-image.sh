#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
"$ROOT/scripts/build-baremetal-elf.sh"
"$ROOT/scripts/build-uefi-loader.sh"
OUT="$ROOT/firmware/baremetal-x86_64/build/crn-uefi.img"
mkdir -p "$(dirname "$OUT")"
python3 "$ROOT/scripts/mkcrn_uefi_img.py" \
  --loader "$ROOT/firmware/baremetal-x86_64/uefi-loader/build/BOOTX64.EFI" \
  --runtime "$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64" \
  --out "$OUT"
echo "UEFI image: $OUT"
