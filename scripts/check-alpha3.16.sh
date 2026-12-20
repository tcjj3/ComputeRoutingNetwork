#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RUNTIME_DIR="$ROOT/firmware/baremetal-x86_64/runtime"
PRE="$RUNTIME_DIR/ga10x_fw_preflight.S"
RUNTIME="$RUNTIME_DIR/build/crn-runtime.elf64"

"$ROOT/scripts/check-alpha3.15.1.sh"

# Real-hardware runtime link window: keep the separate CRN ELF out of the
# firmware-fragmented 1 MiB area used by the upstream monolithic image.
grep -q '\. = 0x04000000;' "$RUNTIME_DIR/linker.ld" || { echo 'runtime linker base is not 64 MiB' >&2; exit 1; }
grep -q '0x08000000' "$RUNTIME_DIR/linker.ld" || { echo 'runtime linker upper-window ASSERT missing' >&2; exit 1; }
grep -q 'KERNEL_MIN_PADDR,        0x04000000' "$ROOT/firmware/baremetal-x86_64/uefi-loader/loader.S" || { echo 'loader/runtime minimum physical address mismatch' >&2; exit 1; }
grep -q 'KERNEL_MAX_PADDR,        0x08000000' "$ROOT/firmware/baremetal-x86_64/uefi-loader/loader.S" || { echo 'loader/runtime maximum physical address mismatch' >&2; exit 1; }

for token in \
  'NV_PMC_BOOT_42' 'NV_USABLE_FB_SIZE_IN_MB' 'NV_FSP_BOOT_STATUS' \
  'NV_PFB_PRI_MMU_WPR2_ADDR_HI' 'NV_HUBMMU_WPR2_ADDR_HI' \
  'NV_GSP_HWCFG2' 'NV_PROM_DATA' '0x52494350' 'g_fwpre_priv_mask'; do
  grep -q "$token" "$PRE" || { echo "missing firmware-preflight token: $token" >&2; exit 1; }
done

TMP=${TMPDIR:-/tmp}/crn-ga10x-fwpre-check-$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM

as --64 --defsym CRN_GA10X_PREFLIGHT=0 --defsym CRN_GPU_MOCK=0 --defsym CRN_GPU_MOBILE_WRITE=0 \
  -o "$TMP/pre-disabled.o" "$PRE"
as --64 --defsym CRN_GA10X_PREFLIGHT=1 --defsym CRN_GPU_MOCK=0 --defsym CRN_GPU_MOBILE_WRITE=1 \
  -o "$TMP/pre-real.o" "$PRE"
as --64 --defsym CRN_GA10X_PREFLIGHT=1 --defsym CRN_GPU_MOCK=1 --defsym CRN_GPU_MOBILE_WRITE=0 \
  -o "$TMP/pre-mock.o" "$PRE"

for sym in \
  crn_bm_ga10x_fw_preflight crn_bm_ga10x_fw_preflight_status \
  crn_bm_ga10x_fw_preflight_reason crn_bm_ga10x_fw_preflight_boot42 \
  crn_bm_ga10x_fw_preflight_priv_mask crn_bm_ga10x_fw_preflight_vbios_off \
  crn_bm_ga10x_fw_preflight_pcir_off; do
  nm "$TMP/pre-real.o" | grep -q " $sym$" || { echo "missing preflight symbol: $sym" >&2; exit 1; }
done

# Complete mock image: same control/readback/restore body, synthetic BAR0 data.
NET_IP=0 RUST_CORE=1 GPU_MOCK=1 GA10X_SUBSTRATE=1 GPU_WRITE=1 \
  GPU_MOBILE_WRITE=0 GA10X_PREFLIGHT=1 "$ROOT/scripts/build-uefi-image.sh"
for sym in \
  crn_bm_ga10x_fw_preflight crn_bm_ga10x_fw_preflight_status \
  crn_bm_ga10x_fw_preflight_vbios_off crn_bm_ga10x_fw_preflight_pcir_off; do
  nm "$RUNTIME" | grep -q " $sym$" || { echo "preflight symbol not linked: $sym" >&2; exit 1; }
done
strings -a "$RUNTIME" | grep -q 'gpu.fwpre.status='
strings -a "$RUNTIME" | grep -q 'FW PREFLIGHT PASS'
readelf -r "$RUNTIME" | grep -q 'There are no relocations in this file.'
if nm -u "$RUNTIME" | grep -q .; then
  echo 'bare-metal ELF has unresolved symbols after firmware preflight integration:' >&2
  nm -u "$RUNTIME" >&2
  exit 1
fi

echo 'alpha.3.16 GA10x/GA106M firmware-preflight static/build checks: OK'
