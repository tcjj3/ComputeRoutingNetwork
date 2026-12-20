#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PREP="$ROOT/firmware/baremetal-x86_64/runtime/ga10x_fwsec_prepare.S"
RUNTIME="$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64"
"$ROOT/scripts/check-alpha3.18.sh"
python3 "$ROOT/scripts/check-fwsec-prep-layout.py"
for token in \
  'wpr_layout' 'gsp_fw_heap_size' 'fwsec_frts' \
  'GSPRM_BOOT_SIZE' 'GSP_FWIMAGE_BYTES' 'RSA3K_SIG_BYTES' \
  'g_fwprep_frts_off' 'g_fwprep_wpr_start' 'g_fwprep_sig_off'; do
  grep -q "$token" "$PREP" || { echo "missing FWSEC prepare token: $token" >&2; exit 1; }
done
grep -q 'GA10X_FWSEC_PREP=1 requires GA10X_FWSEC_PLAN=1' "$ROOT/scripts/build-baremetal-elf.sh" || {
  echo 'FWSEC prepare/plan dependency guard missing' >&2; exit 1;
}
TMP=${TMPDIR:-/tmp}/crn-ga10x-fwprep-check-$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM
as --64 --defsym CRN_GA10X_FWSEC_PREP=0 --defsym CRN_GPU_MOCK=0 -o "$TMP/prep-off.o" "$PREP"
as --64 --defsym CRN_GA10X_FWSEC_PREP=1 --defsym CRN_GPU_MOCK=0 -o "$TMP/prep-real.o" "$PREP"
as --64 --defsym CRN_GA10X_FWSEC_PREP=1 --defsym CRN_GPU_MOCK=1 -o "$TMP/prep-mock.o" "$PREP"
for sym in \
  crn_bm_ga10x_fwsec_prepare crn_bm_ga10x_fwsec_prepare_status \
  crn_bm_ga10x_fwsec_prepare_reason crn_bm_ga10x_fwsec_prepare_frts_off \
  crn_bm_ga10x_fwsec_prepare_wpr_start crn_bm_ga10x_fwsec_prepare_sig_off; do
  nm "$TMP/prep-real.o" | grep -q " $sym$" || { echo "missing FWSEC prepare symbol: $sym" >&2; exit 1; }
done
NET_IP=0 RUST_CORE=1 GPU_MOCK=1 GA10X_SUBSTRATE=1 GPU_WRITE=1 \
  GPU_MOBILE_WRITE=0 GA10X_PREFLIGHT=1 GA10X_FWSEC_DISCOVERY=1 GA10X_FWSEC_PLAN=1 \
  GA10X_FWSEC_PREP=1 "$ROOT/scripts/build-uefi-image.sh"
for sym in crn_bm_ga10x_fwsec_prepare crn_bm_ga10x_fwsec_prepare_status crn_bm_ga10x_fwsec_prepare_frts_off; do
  nm "$RUNTIME" | grep -q " $sym$" || { echo "FWSEC prepare symbol not linked: $sym" >&2; exit 1; }
done
strings -a "$RUNTIME" | grep -q 'gpu.fwprep.status='
strings -a "$RUNTIME" | grep -q 'FWSEC FRTS PREP PASS'
readelf -r "$RUNTIME" | grep -q 'There are no relocations in this file.'
if nm -u "$RUNTIME" | grep -q .; then
  echo 'bare-metal ELF has unresolved symbols after FWSEC prepare integration:' >&2
  nm -u "$RUNTIME" >&2
  exit 1
fi
echo 'alpha.3.19 GA10x/GA106M FWSEC-FRTS prepare static/build checks: OK'
