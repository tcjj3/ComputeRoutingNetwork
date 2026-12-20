#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RUNTIME_DIR="$ROOT/firmware/baremetal-x86_64/runtime"
RUNTIME="$RUNTIME_DIR/build/crn-runtime.elf64"
GATE="$RUNTIME_DIR/ga10x_hw_gate.S"

"$ROOT/scripts/check-alpha3.14.sh"

for token in \
  'orig | 0x6' 'NV_PMC_BOOT_0' 'GPU_MOBILE_WRITE=1' \
  'PCI command restore readback failed'; do
  grep -q "$token" "$GATE" || { echo "missing GA10x write-gate contract token: $token" >&2; exit 1; }
done

TMP=${TMPDIR:-/tmp}/crn-ga10x-writegate-check-$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM

# Compile all policy combinations with the old GNU assembler used by Debian.
as --64 --defsym CRN_GPU_MOCK=0 --defsym CRN_GPU_WRITE=0 --defsym CRN_GPU_MOBILE_WRITE=0 \
  -o "$TMP/gate-disabled.o" "$GATE"
as --64 --defsym CRN_GPU_MOCK=0 --defsym CRN_GPU_WRITE=1 --defsym CRN_GPU_MOBILE_WRITE=0 \
  -o "$TMP/gate-real.o" "$GATE"
as --64 --defsym CRN_GPU_MOCK=0 --defsym CRN_GPU_WRITE=1 --defsym CRN_GPU_MOBILE_WRITE=1 \
  -o "$TMP/gate-mobile.o" "$GATE"
as --64 --defsym CRN_GPU_MOCK=1 --defsym CRN_GPU_WRITE=1 --defsym CRN_GPU_MOBILE_WRITE=0 \
  -o "$TMP/gate-mock.o" "$GATE"

for sym in \
  crn_bm_ga10x_hw_gate crn_bm_ga10x_hw_gate_status crn_bm_ga10x_hw_gate_reason \
  crn_bm_ga10x_hw_gate_orig_cmd crn_bm_ga10x_hw_gate_enabled_cmd \
  crn_bm_ga10x_hw_gate_restored_cmd crn_bm_ga10x_hw_gate_pmc_boot0; do
  nm "$TMP/gate-real.o" | grep -q " $sym$" || { echo "missing write-gate symbol: $sym" >&2; exit 1; }
done

# Build the QEMU-safe mock write path into the complete CRN ELF. The real path
# uses the exact same write/readback/restore body but points at discovered ECAM/BAR0.
NET_IP=1 RUST_CORE=1 GPU_MOCK=1 GA10X_SUBSTRATE=1 GPU_WRITE=1 GPU_MOBILE_WRITE=0 \
  "$ROOT/scripts/build-uefi-image.sh"

for sym in \
  crn_bm_ga10x_hw_gate crn_bm_ga10x_hw_gate_status crn_bm_ga10x_hw_gate_reason \
  crn_bm_mark_phys_uc; do
  nm "$RUNTIME" | grep -q " $sym$" || { echo "GA10x write-gate symbol not linked: $sym" >&2; exit 1; }
done
strings -a "$RUNTIME" | grep -q 'gpu.hwgate.status='
readelf -r "$RUNTIME" | grep -q 'There are no relocations in this file.'
if nm -u "$RUNTIME" | grep -q .; then
  echo 'bare-metal ELF has unresolved symbols after GA10x write-gate integration:' >&2
  nm -u "$RUNTIME" >&2
  exit 1
fi

echo 'alpha.3.15 GA10x reversible write-gate static/build checks: OK'
