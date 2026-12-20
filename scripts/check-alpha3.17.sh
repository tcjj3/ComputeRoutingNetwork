#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RUNTIME_DIR="$ROOT/firmware/baremetal-x86_64/runtime"
DISC="$RUNTIME_DIR/ga10x_fwsec_discovery.S"
RUNTIME="$RUNTIME_DIR/build/crn-runtime.elf64"
UP="$ROOT/third_party/llm.asm/upstream"

"$ROOT/scripts/check-alpha3.16.sh"
command -v nasm >/dev/null 2>&1 || { echo 'nasm not found' >&2; exit 1; }
[ -f "$UP/00-engine/baremetal/drivers/nvidia_ga10x/vbios_fwsec.asm" ] || { echo 'missing pinned upstream vbios_fwsec.asm' >&2; exit 1; }

for token in \
  'vbios_fwsec' 'VBIOS_COPY_BYTES' 'g_fwdisc_vbios_buf' \
  'g_fwdisc_ucode_id' 'g_fwdisc_sig_mask' 'g_fwdisc_engine_mask'; do
  grep -q "$token" "$DISC" || { echo "missing FWSEC-discovery token: $token" >&2; exit 1; }
done

grep -q 'GA10X_FWSEC_DISCOVERY=1 requires GA10X_PREFLIGHT=1' "$ROOT/scripts/build-baremetal-elf.sh" || {
  echo 'FWSEC discovery/preflight dependency guard missing' >&2; exit 1;
}

TMP=${TMPDIR:-/tmp}/crn-ga10x-fwdisc-check-$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM

as --64 --defsym CRN_GA10X_FWSEC_DISCOVERY=0 --defsym CRN_GPU_MOCK=0 -o "$TMP/disc-off.o" "$DISC"
as --64 --defsym CRN_GA10X_FWSEC_DISCOVERY=1 --defsym CRN_GPU_MOCK=0 -o "$TMP/disc-real.o" "$DISC"
as --64 --defsym CRN_GA10X_FWSEC_DISCOVERY=1 --defsym CRN_GPU_MOCK=1 -o "$TMP/disc-mock.o" "$DISC"
nasm -Wall -Werror -f elf64 -I"$UP/00-engine/baremetal/" \
  -o "$TMP/up-vbios-fwsec.o" "$UP/00-engine/baremetal/drivers/nvidia_ga10x/vbios_fwsec.asm"
nm "$TMP/up-vbios-fwsec.o" | grep -q ' T vbios_fwsec$' || { echo 'pinned upstream vbios_fwsec symbol missing' >&2; exit 1; }

for sym in \
  crn_bm_ga10x_fwsec_discovery crn_bm_ga10x_fwsec_discovery_status \
  crn_bm_ga10x_fwsec_discovery_reason crn_bm_ga10x_fwsec_discovery_bit_off \
  crn_bm_ga10x_fwsec_discovery_desc_off crn_bm_ga10x_fwsec_discovery_ucode_id \
  crn_bm_ga10x_fwsec_discovery_sig_mask; do
  nm "$TMP/disc-real.o" | grep -q " $sym$" || { echo "missing FWSEC discovery symbol: $sym" >&2; exit 1; }
done

NET_IP=0 RUST_CORE=1 GPU_MOCK=1 GA10X_SUBSTRATE=1 GPU_WRITE=1 \
  GPU_MOBILE_WRITE=0 GA10X_PREFLIGHT=1 GA10X_FWSEC_DISCOVERY=1 \
  "$ROOT/scripts/build-uefi-image.sh"
for sym in vbios_fwsec crn_bm_ga10x_fwsec_discovery crn_bm_ga10x_fwsec_discovery_status; do
  nm "$RUNTIME" | grep -q " $sym$" || { echo "FWSEC discovery symbol not linked: $sym" >&2; exit 1; }
done
strings -a "$RUNTIME" | grep -q 'gpu.fwdisc.status='
strings -a "$RUNTIME" | grep -q 'FWSEC DESC PASS'
readelf -r "$RUNTIME" | grep -q 'There are no relocations in this file.'
if nm -u "$RUNTIME" | grep -q .; then
  echo 'bare-metal ELF has unresolved symbols after FWSEC descriptor discovery integration:' >&2
  nm -u "$RUNTIME" >&2
  exit 1
fi

# 1 MiB VBIOS copy must still fit comfortably in the 64-128 MiB runtime window.
end_hex=$(nm -n "$RUNTIME" | awk '$3=="_crn_runtime_end" {print $1}')
[ -n "$end_hex" ] || { echo '_crn_runtime_end missing' >&2; exit 1; }
end_dec=$(python3 - "$end_hex" <<'PY2'
import sys
print(int(sys.argv[1], 16))
PY2
)
[ "$end_dec" -le 134217728 ] || { echo 'runtime exceeded 128 MiB window' >&2; exit 1; }

echo 'alpha.3.17 GA10x/GA106M FWSEC descriptor-discovery static/build checks: OK'
