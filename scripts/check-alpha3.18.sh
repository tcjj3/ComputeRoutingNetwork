#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PLAN="$ROOT/firmware/baremetal-x86_64/runtime/ga10x_fwsec_plan.S"
RUNTIME="$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64"
"$ROOT/scripts/check-alpha3.17.sh"
python3 "$ROOT/scripts/check-fwsec-sig-select.py"
for token in \
  'NV_FUSE_OPT_FPF_GSP_UCODE1' 'RSA3K_SIG_BYTES' \
  'g_fwplan_fuse_raw' 'g_fwplan_fuse_ver' 'g_fwplan_sig_index' 'g_fwplan_sig_off'; do
  grep -q "$token" "$PLAN" || { echo "missing FWSEC-plan token: $token" >&2; exit 1; }
done
grep -q 'GA10X_FWSEC_PLAN=1 requires GA10X_FWSEC_DISCOVERY=1' "$ROOT/scripts/build-baremetal-elf.sh" || {
  echo 'FWSEC plan/discovery dependency guard missing' >&2; exit 1;
}
TMP=${TMPDIR:-/tmp}/crn-ga10x-fwplan-check-$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM
as --64 --defsym CRN_GA10X_FWSEC_PLAN=0 --defsym CRN_GPU_MOCK=0 -o "$TMP/plan-off.o" "$PLAN"
as --64 --defsym CRN_GA10X_FWSEC_PLAN=1 --defsym CRN_GPU_MOCK=0 -o "$TMP/plan-real.o" "$PLAN"
as --64 --defsym CRN_GA10X_FWSEC_PLAN=1 --defsym CRN_GPU_MOCK=1 -o "$TMP/plan-mock.o" "$PLAN"
for sym in \
  crn_bm_ga10x_fwsec_plan crn_bm_ga10x_fwsec_plan_status \
  crn_bm_ga10x_fwsec_plan_reason crn_bm_ga10x_fwsec_plan_fuse_reg \
  crn_bm_ga10x_fwsec_plan_fuse_raw crn_bm_ga10x_fwsec_plan_fuse_ver \
  crn_bm_ga10x_fwsec_plan_sig_index crn_bm_ga10x_fwsec_plan_sig_off; do
  nm "$TMP/plan-real.o" | grep -q " $sym$" || { echo "missing FWSEC plan symbol: $sym" >&2; exit 1; }
done
NET_IP=0 RUST_CORE=1 GPU_MOCK=1 GA10X_SUBSTRATE=1 GPU_WRITE=1 \
  GPU_MOBILE_WRITE=0 GA10X_PREFLIGHT=1 GA10X_FWSEC_DISCOVERY=1 GA10X_FWSEC_PLAN=1 \
  "$ROOT/scripts/build-uefi-image.sh"
for sym in crn_bm_ga10x_fwsec_plan crn_bm_ga10x_fwsec_plan_status crn_bm_ga10x_fwsec_plan_sig_off; do
  nm "$RUNTIME" | grep -q " $sym$" || { echo "FWSEC plan symbol not linked: $sym" >&2; exit 1; }
done
strings -a "$RUNTIME" | grep -q 'gpu.fwplan.status='
strings -a "$RUNTIME" | grep -q 'FWSEC PLAN PASS'
readelf -r "$RUNTIME" | grep -q 'There are no relocations in this file.'
if nm -u "$RUNTIME" | grep -q .; then
  echo 'bare-metal ELF has unresolved symbols after FWSEC launch-plan integration:' >&2
  nm -u "$RUNTIME" >&2
  exit 1
fi
echo 'alpha.3.18 GA10x/GA106M FWSEC launch-plan static/build checks: OK'
