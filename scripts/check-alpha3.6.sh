#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

"$ROOT/scripts/check-alpha3.5.sh"
RUNTIME_DIR="$ROOT/firmware/baremetal-x86_64/runtime"
RUNTIME="$RUNTIME_DIR/build/crn-runtime.elf64"
LOADER="$ROOT/firmware/baremetal-x86_64/uefi-loader/loader.S"
BOOT="$RUNTIME_DIR/boot.S"

nm "$RUNTIME" | grep -q ' smp_bringup$'
nm "$RUNTIME" | grep -q ' find_madt$'
nm "$RUNTIME" | grep -q ' parse_madt_cpus$'
nm "$RUNTIME" | grep -q ' install_ap_trampoline$'
nm "$RUNTIME" | grep -q ' ap_entry64$'
nm "$RUNTIME" | grep -q ' ap_trampoline_start$'
nm "$RUNTIME" | grep -q ' ap_trampoline_end$'
strings -a "$RUNTIME" | grep -q 'smp.detected='
strings -a "$RUNTIME" | grep -q 'smp.online='

# The copied AP trampoline must be fully position-independent; the final ELF
# must remain relocation-free just like the pinned llm.asm substrate.
readelf -r "$RUNTIME" | grep -q 'There are no relocations in this file.'

# Keep trampoline code below the mailbox/control area at 0x8F80.
python3 - "$RUNTIME" <<'PY'
import subprocess, sys
p=sys.argv[1]
out=subprocess.check_output(['nm','-n',p], text=True)
syms={}
for line in out.splitlines():
    parts=line.split()
    if len(parts)>=3 and parts[2] in {'ap_trampoline_start','ap_trampoline_end'}:
        syms[parts[2]]=int(parts[0],16)
start=syms['ap_trampoline_start']; end=syms['ap_trampoline_end']
size=end-start
if size <= 0 or size >= 0xF80:
    raise SystemExit(f'AP trampoline size invalid: 0x{size:x}')
print(f'AP trampoline size: 0x{size:x} (< 0xF80): OK')
PY

# Guard the exact upstream-inspired SMP shape.
grep -q 'TRAMP_BASE.*0x00008000' "$BOOT"
grep -q '0x00004500' "$BOOT"             # INIT
grep -q '0x00004600 | TRAMP_VECTOR' "$BOOT" # SIPI
grep -q 'lock incl g_smp_online' "$BOOT"
grep -q 'call smp_bringup' "$BOOT"
grep -q 'TRAMP_BASE.*0x00008000' "$LOADER"
grep -q 'BS_ALLOCATE_PAGES' "$LOADER"

echo "alpha.3.6 SMP static/build checks: OK"
