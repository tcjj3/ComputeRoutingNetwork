#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

"$ROOT/scripts/check-alpha3.3.sh"

RUNTIME="$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64"
LOADER_OBJ="$ROOT/firmware/baremetal-x86_64/uefi-loader/build/loader.o"

strings -a "$RUNTIME" | grep -q 'idt=exceptions-ready'
strings -a "$RUNTIME" | grep -q '\[CRN EXCEPTION\] vector='
nm "$RUNTIME" | grep -q ' isr_stub_6$'
nm "$RUNTIME" | grep -q ' idt64$'

nm "$LOADER_OBJ" | grep -q ' capture_gop$'
nm "$LOADER_OBJ" | grep -q ' validate_rsdp$'
nm "$LOADER_OBJ" | grep -q ' grow_mmap_buffer$'

# Compile the deliberate #UD path and verify that UD2 is really present.
FAULT_TEST=1 "$ROOT/scripts/build-baremetal-elf.sh" >/dev/null
FAULT_ELF="$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64"
strings -a "$FAULT_ELF" | grep -q 'fault_test=UD2'
objdump -d "$FAULT_ELF" | grep -q 'ud2'

# Leave normal artifacts behind for the ordinary boot command.
FAULT_TEST=0 "$ROOT/scripts/build-uefi-image.sh" >/dev/null

echo "alpha.3.4 hardening static/build checks: OK"
