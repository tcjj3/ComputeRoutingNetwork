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

TMP=${TMPDIR:-/tmp}/crn-net-run-$$
mkdir -p "$TMP"
trap 'kill ${PEER_PID:-} 2>/dev/null || true; rm -rf "$TMP"' EXIT INT TERM
PEER_LOG="$TMP/peer.log"
"$ROOT/tools/crn_l2_peer.py" --timeout 30 >"$PEER_LOG" 2>&1 &
PEER_PID=$!
sleep 0.1
IMG="$ROOT/firmware/baremetal-x86_64/build/crn-uefi.img"

if [ -n "$VARS" ]; then
  cp "$VARS" "$TMP/vars.fd"
  "$QEMU" \
    -machine q35 -m 512M -smp 4 \
    -drive if=pflash,format=raw,readonly=on,file="$CODE" \
    -drive if=pflash,format=raw,file="$TMP/vars.fd" \
    -drive if=virtio,format=raw,file="$IMG" \
    -serial stdio -display none -monitor none \
    -netdev socket,id=n0,udp=127.0.0.1:17001,localaddr=127.0.0.1:17002 \
    -device virtio-net-pci,netdev=n0,disable-modern=on \
    -device qemu-xhci -no-reboot -no-shutdown
else
  "$QEMU" \
    -machine q35 -m 512M -smp 4 -bios "$CODE" \
    -drive if=virtio,format=raw,file="$IMG" \
    -serial stdio -display none -monitor none \
    -netdev socket,id=n0,udp=127.0.0.1:17001,localaddr=127.0.0.1:17002 \
    -device virtio-net-pci,netdev=n0,disable-modern=on \
    -device qemu-xhci -no-reboot -no-shutdown
fi
