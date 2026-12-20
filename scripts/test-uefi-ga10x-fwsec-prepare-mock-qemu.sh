#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
UP="$ROOT/third_party/llm.asm/upstream"
command -v nasm >/dev/null 2>&1 || { echo 'nasm not found' >&2; exit 1; }
[ -f "$UP/00-engine/baremetal/drivers/nvidia_ga10x/vbios_fwsec.asm" ] || "$ROOT/scripts/fetch-llm-asm.sh" "$UP"
NET_IP=0 RUST_CORE=1 GPU_MOCK=1 GA10X_SUBSTRATE=1 GPU_WRITE=1 \
  GPU_MOBILE_WRITE=0 GA10X_PREFLIGHT=1 GA10X_FWSEC_DISCOVERY=1 GA10X_FWSEC_PLAN=1 \
  GA10X_FWSEC_PREP=1 "$ROOT/scripts/build-uefi-image.sh"
QEMU=${QEMU:-qemu-system-x86_64}
CODE=""; VARS=""
for p in /usr/share/OVMF/OVMF_CODE.fd /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/edk2/ovmf/OVMF_CODE.fd; do [ -f "$p" ] && { CODE=$p; break; }; done
for p in /usr/share/OVMF/OVMF_VARS.fd /usr/share/OVMF/OVMF_VARS_4M.fd /usr/share/edk2/ovmf/OVMF_VARS.fd; do [ -f "$p" ] && { VARS=$p; break; }; done
[ -n "$CODE" ] || { echo 'OVMF firmware not found' >&2; exit 1; }
TMP=${TMPDIR:-/tmp}/crn-ga10x-fwprep-smoke-$$
mkdir -p "$TMP"; trap 'rm -rf "$TMP"' EXIT INT TERM
SERIAL="$TMP/serial.log"; IMG="$ROOT/firmware/baremetal-x86_64/build/crn-uefi.img"
set +e
if [ -n "$VARS" ]; then
  cp "$VARS" "$TMP/vars.fd"
  timeout 10 "$QEMU" -machine q35 -m 512M -smp 4 \
    -drive if=pflash,format=raw,readonly=on,file="$CODE" \
    -drive if=pflash,format=raw,file="$TMP/vars.fd" \
    -drive if=virtio,format=raw,file="$IMG" \
    -serial "file:$SERIAL" -display none -monitor none -no-reboot -no-shutdown >/dev/null 2>&1
else
  timeout 10 "$QEMU" -machine q35 -m 512M -smp 4 -bios "$CODE" \
    -drive if=virtio,format=raw,file="$IMG" \
    -serial "file:$SERIAL" -display none -monitor none -no-reboot -no-shutdown >/dev/null 2>&1
fi
rc=$?; set -e
[ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || { cat "$SERIAL" >&2; exit "$rc"; }
cat "$SERIAL"
grep -q 'gpu.fwplan.status=0x00000000000000FF reason=0x0000000000000000' "$SERIAL"
grep -q 'gpu.fwprep.status=0x00000000000000FF reason=0x0000000000000000' "$SERIAL"
grep -q 'usable.fb=0x0000000180000000 gsp.heap=0x0000000007F00000 frts.off=0x000000017FE00000' "$SERIAL"
grep -q 'wpr.start=0x0000000172C00000 wpr.end=0x000000017FF00000 fwsec.bytes=0x0000000000000800' "$SERIAL"
grep -q 'sig.off=0x0000000000000000 restored.cmd=0x0000000000000001' "$SERIAL"
grep -q 'SELF_READY' "$SERIAL"
echo 'alpha.3.19 QEMU FWSEC-FRTS prepare mock smoke: OK'
