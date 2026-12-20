#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

"$ROOT/scripts/check-alpha3.4.sh"

RUNTIME="$ROOT/firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64"

nm "$RUNTIME" | grep -q ' discover_acpi_pcie$'
nm "$RUNTIME" | grep -q ' validate_sdt$'
nm "$RUNTIME" | grep -q ' enumerate_mcfg_allocation$'
nm "$RUNTIME" | grep -q ' mark_ecam_uc$'
strings -a "$RUNTIME" | grep -q 'acpi.mcfg='
strings -a "$RUNTIME" | grep -q 'pcie.ecam.base='
strings -a "$RUNTIME" | grep -q 'pci.total='
strings -a "$RUNTIME" | grep -q 'pci.fn='

# 16 GiB / 2 MiB = 8192 huge-page leaves; static source guard keeps the
# discovery map from silently shrinking back to the old 1 GiB smoke map.
grep -q 'cmpl \$8192' "$ROOT/firmware/baremetal-x86_64/runtime/boot.S"
grep -q 'skip (16 \* 4096)' "$ROOT/firmware/baremetal-x86_64/runtime/boot.S"

# Discovery is read-only by construction in alpha.3.5: no PCI config-space
# output instructions or BAR sizing stores are introduced by this milestone.
# (COM1 serial outb remains expected elsewhere in the runtime.)
python3 - "$ROOT/firmware/baremetal-x86_64/runtime/boot.S" <<'PY'
import pathlib, sys
s = pathlib.Path(sys.argv[1]).read_text()
start = s.index('/* ACPI -> XSDT/RSDT -> MCFG -> ECAM discovery.')
# Keep this guard scoped to the discovery implementation itself. Later milestones
# legitimately add PCI/network code (including outb) before the COM1 section, so
# using the COM1 comment as the end marker creates a false positive.
end_marker = '.size discover_acpi_pcie, .-discover_acpi_pcie'
end = s.index(end_marker, start) + len(end_marker)
block = s[start:end]
for forbidden in ('movw %ax, (', 'movl %eax, (%r11)', 'outb', 'outl'):
    if forbidden in block:
        raise SystemExit(f'write-capable PCI discovery primitive found: {forbidden}')
print('PCIe discovery read-only source check: OK')
PY


# Control-flow guard: PCIe discovery must be after the framebuffer join, not
# hidden inside only the GOP-present or GOP-absent arm. This catches the exact
# alpha.3.5 runtime bug where every symbol was linked but the call was skipped
# whenever a valid GOP framebuffer existed.
python3 - "$ROOT/firmware/baremetal-x86_64/runtime/boot.S" <<'PY'
import pathlib, sys
s = pathlib.Path(sys.argv[1]).read_text()
join = s.index('.Lafter_fb:')
call = s.index('call discover_acpi_pcie', join)
mb = s.index('.Lmultiboot_handoff:', join)
if not (join < call < mb):
    raise SystemExit('PCIe discovery is not on the common UEFI post-framebuffer path')
# Both arms must converge on the common label.
pre = s[s.index('testq $CRN_BOOT_FLAG_FRAMEBUFFER'):join]
if 'jmp .Lafter_fb' not in pre or '.Lno_fb:' not in pre:
    raise SystemExit('framebuffer paths do not converge before PCIe discovery')
print('PCIe discovery control-flow check: OK')
PY

echo "alpha.3.5 ACPI/PCIe discovery static/build checks: OK"
