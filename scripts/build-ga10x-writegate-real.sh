#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUT="$ROOT/firmware/baremetal-x86_64/build/crn-ga10x-writegate-real.img"
OUT_RUNTIME="$ROOT/firmware/baremetal-x86_64/build/crn-ga10x-writegate-runtime.elf64"
OUT_EFI="$ROOT/firmware/baremetal-x86_64/build/crn-ga10x-loader.efi"
MOBILE=${GPU_MOBILE_WRITE:-0}

case "$MOBILE" in 0|1) ;; *) echo 'GPU_MOBILE_WRITE must be 0 or 1' >&2; exit 2;; esac

cat >&2 <<MSG
Building CRN GA10x real-hardware write-gate image.
This image may write PCI command bits Memory Space + Bus Master on a qualified
NVIDIA GA10x function, read BAR0 NV_PMC_BOOT_0, then restore the original
command. The final readbacks are also rendered through the CRN GOP diagnostic
mirror when a supported framebuffer is available. It does NOT upload firmware
or create GPU channels.
GPU_MOBILE_WRITE=$MOBILE
MSG

NET_IP=0 RUST_CORE=1 GPU_MOCK=0 GA10X_SUBSTRATE=1 GPU_WRITE=1 GPU_MOBILE_WRITE="$MOBILE" \
  "$ROOT/scripts/build-uefi-image.sh"
cp "$ROOT/firmware/baremetal-x86_64/build/crn-uefi.img" "$OUT"
cp "$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64" "$OUT_RUNTIME"
cp "$ROOT/firmware/baremetal-x86_64/uefi-loader/build/BOOTX64.EFI" "$OUT_EFI"
echo "real-hardware write-gate image: $OUT"
echo "ESP loader: $OUT_EFI"
echo "ESP runtime: $OUT_RUNTIME (copy as \\CRN\\RUNTIME.ELF)"
