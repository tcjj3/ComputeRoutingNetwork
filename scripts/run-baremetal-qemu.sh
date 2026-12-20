#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
ELF="$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf"

if ! command -v qemu-system-x86_64 >/dev/null 2>&1; then
    echo "qemu-system-x86_64 is required (Debian: sudo apt install qemu-system-x86)" >&2
    exit 1
fi

[ -f "$ELF" ] || "$ROOT/scripts/build-baremetal-elf.sh" >/dev/null

# The ELF32 container is only a Multiboot-1 loader compatibility wrapper.
# _start immediately transitions to x86-64 long mode and executes the same
# bytes as the canonical crn-runtime.elf64 image.
exec qemu-system-x86_64 \
    -machine q35 \
    -m 512M \
    -smp 2 \
    -kernel "$ELF" \
    -display none \
    -monitor none \
    -serial stdio \
    -nic none \
    -no-reboot \
    -no-shutdown
