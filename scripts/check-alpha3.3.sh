#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

"$ROOT/scripts/check-alpha3.2.sh"
"$ROOT/scripts/build-uefi-loader.sh"

EFI="$ROOT/firmware/baremetal-x86_64/uefi-loader/build/BOOTX64.EFI"
RUNTIME="$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64"

file "$EFI" | grep -q 'PE32+'
objdump -p "$EFI" | grep -q 'Subsystem.*EFI application'
objdump -h "$EFI" | grep -q '\.reloc'

# The runtime must expose both handoff modes and explicit ownership milestones.
strings -a "$RUNTIME" | grep -q 'handoff=uefi-crn-bootinfo-v1'
strings -a "$RUNTIME" | grep -q 'boot_services=exited'
strings -a "$RUNTIME" | grep -q 'paging=crn-private'

"$ROOT/scripts/build-uefi-image.sh"

echo "alpha.3.3 static/build checks: OK"
