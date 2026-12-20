#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

"$ROOT/scripts/check-portability.sh"
"$ROOT/scripts/check-boot-abi.py"

# Guard the first-level bootstrap page-table wiring. A self-referential PML4
# entry here causes an immediate page-walk failure/triple fault before COM1.
grep -A2 'movl \$pdpt_table, %eax' \
    "$ROOT/firmware/baremetal-x86_64/runtime/boot.S" | \
    grep -q 'movl %eax, pml4_table'
"$ROOT/scripts/build-baremetal-elf.sh"
