#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUT="$ROOT/firmware/baremetal-x86_64/build/crn-ga10x-fwsec-discovery-real.img"
OUT_RUNTIME="$ROOT/firmware/baremetal-x86_64/build/crn-ga10x-fwsec-discovery-runtime.elf64"
OUT_EFI="$ROOT/firmware/baremetal-x86_64/build/crn-ga10x-loader.efi"
MOBILE=${GPU_MOBILE_WRITE:-0}

case "$MOBILE" in 0|1) ;; *) echo 'GPU_MOBILE_WRITE must be 0 or 1' >&2; exit 2;; esac

cat >&2 <<MSG
Building CRN GA10x FWSEC-descriptor discovery real-hardware image.
This image reuses the pinned upstream llm.asm vbios_fwsec() parser.  It copies
the read-only 1 MiB VBIOS PROM window into ordinary RAM, discovers BIT/FWSEC
metadata, then restores the original PCI command.  It does NOT reset/execute
Falcon, upload FWSEC/GSP firmware, issue GPU DMA, or create compute channels.
GPU_MOBILE_WRITE=$MOBILE
MSG

NET_IP=0 RUST_CORE=1 GPU_MOCK=0 GA10X_SUBSTRATE=1 GPU_WRITE=1 \
  GPU_MOBILE_WRITE="$MOBILE" GA10X_PREFLIGHT=1 GA10X_FWSEC_DISCOVERY=1 \
  "$ROOT/scripts/build-uefi-image.sh"
cp "$ROOT/firmware/baremetal-x86_64/build/crn-uefi.img" "$OUT"
cp "$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64" "$OUT_RUNTIME"
cp "$ROOT/firmware/baremetal-x86_64/uefi-loader/build/BOOTX64.EFI" "$OUT_EFI"
echo "real-hardware FWSEC discovery image: $OUT"
echo "ESP loader: $OUT_EFI"
echo "ESP runtime: $OUT_RUNTIME (copy as \\CRN\\RUNTIME.ELF)"
