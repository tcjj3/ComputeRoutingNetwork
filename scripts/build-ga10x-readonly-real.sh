#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUT="$ROOT/firmware/baremetal-x86_64/build/crn-ga10x-readonly-real.img"
OUT_RUNTIME="$ROOT/firmware/baremetal-x86_64/build/crn-ga10x-readonly-runtime.elf64"
OUT_EFI="$ROOT/firmware/baremetal-x86_64/build/crn-ga10x-loader.efi"

cat >&2 <<MSG
Building CRN GA10x read-only real-hardware diagnostic image.
This image discovers PCI/GA106M state and renders the result through the GOP
framebuffer after ExitBootServices. GPU_WRITE=0: it does not modify NVIDIA PCI
command state and does not upload firmware or create GPU channels.
MSG

NET_IP=0 RUST_CORE=1 GPU_MOCK=0 GA10X_SUBSTRATE=1 GPU_WRITE=0 GPU_MOBILE_WRITE=0 \
  "$ROOT/scripts/build-uefi-image.sh"
cp "$ROOT/firmware/baremetal-x86_64/build/crn-uefi.img" "$OUT"
cp "$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64" "$OUT_RUNTIME"
cp "$ROOT/firmware/baremetal-x86_64/uefi-loader/build/BOOTX64.EFI" "$OUT_EFI"
echo "real-hardware read-only diagnostic image: $OUT"
echo "ESP loader: $OUT_EFI"
echo "ESP runtime: $OUT_RUNTIME (copy as \\CRN\\RUNTIME.ELF)"
