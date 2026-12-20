#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
UP="$ROOT/third_party/llm.asm/upstream"

command -v nasm >/dev/null 2>&1 || { echo 'nasm not found' >&2; exit 1; }
[ -f "$UP/00-engine/baremetal/drivers/nvidia_ga10x/r610_rpc.asm" ] || "$ROOT/scripts/fetch-llm-asm.sh" "$UP"
NET_IP=0 RUST_CORE=1 GPU_MOCK=1 GA10X_SUBSTRATE=1 GPU_WRITE=1 \
  GPU_MOBILE_WRITE=0 GA10X_PREFLIGHT=1 "$ROOT/scripts/build-uefi-image.sh"

QEMU=${QEMU:-qemu-system-x86_64}
CODE=""; VARS=""
for p in /usr/share/OVMF/OVMF_CODE.fd /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/edk2/ovmf/OVMF_CODE.fd; do [ -f "$p" ] && { CODE=$p; break; }; done
for p in /usr/share/OVMF/OVMF_VARS.fd /usr/share/OVMF/OVMF_VARS_4M.fd /usr/share/edk2/ovmf/OVMF_VARS.fd; do [ -f "$p" ] && { VARS=$p; break; }; done
[ -n "$CODE" ] || { echo 'OVMF firmware not found' >&2; exit 1; }

TMP=${TMPDIR:-/tmp}/crn-ga10x-fwpre-smoke-$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM
SERIAL="$TMP/serial.log"
IMG="$ROOT/firmware/baremetal-x86_64/build/crn-uefi.img"
set +e
if [ -n "$VARS" ]; then
  cp "$VARS" "$TMP/vars.fd"
  timeout 10 "$QEMU" -machine q35 -m 512M -smp 4 \
    -drive if=pflash,format=raw,readonly=on,file="$CODE" \
    -drive if=pflash,format=raw,file="$TMP/vars.fd" \
    -drive if=virtio,format=raw,file="$IMG" \
    -serial "file:$SERIAL" -display none -monitor none \
    -no-reboot -no-shutdown >/dev/null 2>&1
else
  timeout 10 "$QEMU" -machine q35 -m 512M -smp 4 -bios "$CODE" \
    -drive if=virtio,format=raw,file="$IMG" \
    -serial "file:$SERIAL" -display none -monitor none \
    -no-reboot -no-shutdown >/dev/null 2>&1
fi
rc=$?; set -e
[ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || { cat "$SERIAL" >&2; exit "$rc"; }
cat "$SERIAL"

grep -q 'gpu.ga10x.probe=0x0000000000000003 device=0x00000000250410DE' "$SERIAL"
grep -q 'gpu.hwgate.status=0x000000000000000F reason=0x0000000000000000' "$SERIAL"
grep -q 'gpu.fwpre.status=0x00000000000000FF reason=0x0000000000000000' "$SERIAL"
grep -q 'boot0=0x00000000172000A1 boot42=0x00000000176A1000 vram.mib=0x0000000000001800' "$SERIAL"
grep -q 'priv.mask=0x000000000000000F vbios.off=0x0000000000000000 pcir.off=0x0000000000000020 restored.cmd=0x0000000000000001' "$SERIAL"
grep -q 'SELF_READY' "$SERIAL"

echo 'alpha.3.16 QEMU GA10x firmware-preflight mock smoke: OK (BAR0 state + VBIOS PCIR + restore)'
