#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
"$ROOT/scripts/build-uefi-image.sh"

QEMU=${QEMU:-qemu-system-x86_64}
command -v "$QEMU" >/dev/null 2>&1 || {
  echo "qemu-system-x86_64 not found (Debian: sudo apt install qemu-system-x86)" >&2
  exit 1
}
CODE=""; VARS=""
for p in /usr/share/OVMF/OVMF_CODE.fd /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/edk2/ovmf/OVMF_CODE.fd; do
  [ -f "$p" ] && { CODE=$p; break; }
done
for p in /usr/share/OVMF/OVMF_VARS.fd /usr/share/OVMF/OVMF_VARS_4M.fd /usr/share/edk2/ovmf/OVMF_VARS.fd; do
  [ -f "$p" ] && { VARS=$p; break; }
done
[ -n "$CODE" ] || { echo "OVMF firmware not found (Debian: sudo apt install ovmf)" >&2; exit 1; }

TMP=${TMPDIR:-/tmp}/crn-smp-smoke-$$
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT INT TERM
SERIAL="$TMP/serial.log"
IMG="$ROOT/firmware/baremetal-x86_64/build/crn-uefi.img"

set +e
if [ -n "$VARS" ]; then
  cp "$VARS" "$TMP/vars.fd"
  timeout 8 "$QEMU" \
    -machine q35 -m 512M -smp 4 \
    -drive if=pflash,format=raw,readonly=on,file="$CODE" \
    -drive if=pflash,format=raw,file="$TMP/vars.fd" \
    -drive if=virtio,format=raw,file="$IMG" \
    -serial "file:$SERIAL" -display none -monitor none \
    -device e1000,netdev=n0 -netdev user,id=n0 -device qemu-xhci \
    -no-reboot -no-shutdown >/dev/null 2>&1
else
  timeout 8 "$QEMU" \
    -machine q35 -m 512M -smp 4 -bios "$CODE" \
    -drive if=virtio,format=raw,file="$IMG" \
    -serial "file:$SERIAL" -display none -monitor none \
    -device e1000,netdev=n0 -netdev user,id=n0 -device qemu-xhci \
    -no-reboot -no-shutdown >/dev/null 2>&1
fi
rc=$?
set -e
[ "$rc" -eq 0 ] || [ "$rc" -eq 124 ] || { cat "$SERIAL" >&2; exit "$rc"; }

cat "$SERIAL"
grep -q 'smp.detected=0x0000000000000004 aps=0x0000000000000003' "$SERIAL"
grep -q 'smp.online=0x0000000000000004 target=0x0000000000000004' "$SERIAL"
grep -q 'SELF_READY' "$SERIAL"
echo 'alpha.3.6 QEMU SMP smoke: OK (4/4 CPUs online)'
