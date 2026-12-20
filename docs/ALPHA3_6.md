# v0.1-alpha.3.6 — SMP bring-up

## Goal

Make additional processors actually enter the CRN-owned x86-64 environment without coupling CPU boot to CRN scheduling.

## Reused upstream substrate

Pinned upstream: `alesha-pro/llm.asm@80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5` (MIT).

The implementation deliberately follows `02-baremetal-os/smp.asm` and its constants: ACPI MADT discovery, Local APIC INIT-SIPI-SIPI, a position-independent 16→32→64-bit trampoline at physical `0x8000`, private AP stacks, and atomic online accounting.

## Alpha.3.6 boundary

Included:
- MADT CPU enumeration
- xAPIC MMIO mode
- targeted INIT-SIPI-SIPI
- per-AP stack/GDT/IDT
- bounded online wait

Deferred:
- x2APIC mode
- AP work queues / thread pool
- CRN stage execution on APs
- interrupt-driven idle/wake

## Expected QEMU smoke

With `-smp 4`:

```text
smp.madt=0x... lapic.base=0x00000000FEE00000 bsp.apic=0x...
smp.detected=0x0000000000000004 aps=0x0000000000000003
smp.online=0x0000000000000004 target=0x0000000000000004
SELF_READY
```
