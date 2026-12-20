# CRN x86-64 bare-metal runtime

The dedicated-hardware path is now split into two deliberately small pieces:

```text
UEFI firmware
  -> BOOTX64.EFI                 llm.asm-derived substrate
  -> crn-runtime.elf64           canonical freestanding CRN ELF
  -> CRN BootInfo v1
  -> CRN-owned stack / CR3
  -> runtime/platform layer
  -> crn-runtime-core
```

## Native UEFI path (alpha.3.5)

Build everything and construct a raw FAT32 boot image:

```bash
./scripts/build-uefi-image.sh
```

Run with OVMF:

```bash
./scripts/run-uefi-qemu.sh
```

Expected serial markers now include:

```text
idt=exceptions-ready
handoff=uefi-crn-bootinfo-v1
boot_services=exited
mmap.bytes=... desc.size=...
acpi.rsdp.valid=...
gop.base=... width=... height=...
paging=crn-private
SELF_READY
```

Fault-path validation:

```bash
./scripts/run-uefi-fault-qemu.sh
```

Expected final report starts with `[CRN EXCEPTION] vector=0x...0006` for the
deliberate `UD2`.

The UEFI loader is intentionally not a second runtime. It only discovers the
boot volume, loads the ELF64 `PT_LOAD` segments, prepares BootInfo, exits Boot
Services and jumps. Long-lived CRN behavior belongs in the ELF.

## Multiboot regression path

The same runtime bytes remain wrapped as `build/crn-runtime.elf` for the fast
QEMU/GRUB smoke path:

```bash
./scripts/run-baremetal-qemu.sh
```

Expected handoff marker:

```text
handoff=multiboot-smoke
```

## Upstream reuse

The boot design and firmware mechanics are derived from pinned
`alesha-pro/llm.asm` commit
`80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5` (MIT). See
`third_party/llm.asm/ADOPTION.md` and `NOTICE.md`.


## ACPI / PCIe discovery (alpha.3.5)

After the UEFI handoff and private CR3 switch, the runtime validates the root
SDT, locates MCFG, converts each ECAM aperture to UC page-table entries and
performs read-only PCIe discovery. The discovery pass never sizes BARs and
never writes PCI configuration space. This is a visibility milestone only.


## SMP bring-up (alpha.3.6)

The runtime reuses the pinned llm.asm SMP shape: validated MADT enumeration, xAPIC MMIO, a position-independent trampoline copied to physical `0x8000`, targeted INIT-SIPI-SIPI, private AP stacks, and atomic online accounting. APs are deliberately parked after initialization; no CRN work is dispatched in this milestone.
