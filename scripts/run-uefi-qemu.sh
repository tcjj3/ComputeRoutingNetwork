#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
"$ROOT/scripts/build-uefi-image.sh"

QEMU=${QEMU:-qemu-system-x86_64}
command -v "$QEMU" >/dev/null 2>&1 || {
  echo "qemu-system-x86_64 not found (Debian: sudo apt install qemu-system-x86)" >&2
  exit 1
}

CODE=""
VARS=""
for p in \
  /usr/share/OVMF/OVMF_CODE.fd \
  /usr/share/OVMF/OVMF_CODE_4M.fd \
  /usr/share/edk2/ovmf/OVMF_CODE.fd; do
  [ -f "$p" ] && { CODE=$p; break; }
done
for p in \
  /usr/share/OVMF/OVMF_VARS.fd \
  /usr/share/OVMF/OVMF_VARS_4M.fd \
  /usr/share/edk2/ovmf/OVMF_VARS.fd; do
  [ -f "$p" ] && { VARS=$p; break; }
done

[ -n "$CODE" ] || {
  echo "OVMF firmware not found (Debian: sudo apt install ovmf)" >&2
  exit 1
}

IMG="$ROOT/firmware/baremetal-x86_64/build/crn-uefi.img"
if [ -n "$VARS" ]; then
  TMPDIR=${TMPDIR:-/tmp}
  VARSCOPY="$TMPDIR/crn-ovmf-vars-$$.fd"
  cp "$VARS" "$VARSCOPY"
  trap 'rm -f "$VARSCOPY"' EXIT INT TERM
  exec "$QEMU" \
    -machine q35 -m 512M -smp 2 \
    -drive if=pflash,format=raw,readonly=on,file="$CODE" \
    -drive if=pflash,format=raw,file="$VARSCOPY" \
    -drive if=virtio,format=raw,file="$IMG" \
    -serial stdio -display none -monitor none -net none \
    -no-reboot -no-shutdown
else
  exec "$QEMU" \
    -machine q35 -m 512M -smp 2 \
    -bios "$CODE" \
    -drive if=virtio,format=raw,file="$IMG" \
    -serial stdio -display none -monitor none -net none \
    -no-reboot -no-shutdown
fi
