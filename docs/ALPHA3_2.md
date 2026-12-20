# v0.1-alpha.3.2 — First Bootable CRN ELF

## Goal

Turn the platform-neutral work from alpha.3.1 into a real freestanding x86-64
ELF artifact without yet mixing in GPU, NIC or model-runtime complexity.

The milestone intentionally follows the proven dual-container pattern used by
the pinned `llm.asm` bare-metal implementation:

1. build one canonical **ELF64** runtime image;
2. keep that ELF64 as the future custom-UEFI-loader payload;
3. create an **ELF32 Multiboot-1 compatibility wrapper** with `objcopy` for
   QEMU `-kernel` and GRUB2 testing;
4. both containers carry the same x86 code and immediately converge in the
   same 64-bit runtime entry.

## Artifacts

`firmware/baremetal-x86_64/runtime/build/crn-runtime.elf64`
: Canonical static freestanding x86-64 image. This is the image the
  `llm.asm`-derived UEFI loader will consume.

`firmware/baremetal-x86_64/runtime/build/crn-runtime.elf`
: ELF32 container produced from the same image for standard Multiboot-1
  loaders. The CPU still transitions to and runs in x86-64 long mode.

## What the smoke runtime does

- exposes a Multiboot-1 header in the first 8 KiB;
- exposes a CRN UEFI discovery header (`CRNUEFI1`) beside it;
- enters with interrupts disabled;
- constructs a private 0..1 GiB identity map using 2 MiB pages;
- enables PAE + EFER.LME + paging;
- loads a private 64-bit GDT;
- abandons the loader stack and switches to a CRN-owned bootstrap stack;
- initializes COM1 at 115200 8N1;
- prints:

```text
CRN bare-metal runtime alive
runtime=ELF64 freestanding
handoff=multiboot-smoke
SELF_READY
```

- halts in the runtime rather than returning to a host OS.

This is deliberately a bootstrap proof, not yet a general OS kernel.

## CRN BootInfo v1

`crn-boot-abi` freezes the loader -> ELF ABI before the custom UEFI loader is
integrated. `BootInfo` contains only platform handoff data:

- final raw UEFI memory map pointer/size/descriptor metadata;
- ACPI RSDP;
- preloaded boot modules;
- GOP framebuffer metadata;
- flags, magic, version and struct size.

No `Vec`, `String`, Rust references, allocator ownership or CRN logical state
crosses the firmware boundary.

The matching NASM offsets live in:

`firmware/baremetal-x86_64/uefi/crn_bootinfo.inc`

`./scripts/check-boot-abi.py` verifies the frozen numeric layout; Rust unit
tests freeze the C-ABI structure sizes.

## Validation

Full milestone check:

```bash
./scripts/check-alpha3.2.sh
```

This performs:

1. no_std portability checks;
2. all workspace unit tests;
3. BootInfo ABI checks;
4. assembly/link of the ELF64 runtime;
5. creation and structural validation of the ELF32 Multiboot wrapper.

QEMU execution is intentionally separate because QEMU is an optional package:

```bash
./scripts/run-baremetal-qemu.sh
```

Exit with the QEMU monitor/terminal control appropriate to the local setup;
the guest intentionally remains halted after reaching `SELF_READY`.

## What is deliberately not implemented yet

- custom `BOOTX64.EFI` integration;
- final UEFI memory-map handoff;
- IDT/TSS/exceptions beyond the minimal smoke path;
- frame allocator;
- SMP bring-up;
- NIC/network membership;
- NVMe;
- NVIDIA GA10x GPU bring-up;
- linking the Rust `crn-runtime-core` into the freestanding image.

Those already have identified upstream substrate or existing CRN core code.
They are split into later slices so a boot failure is not confused with a Rust
cross-target, network or GPU problem.

## Graduation criteria

- alpha.3.1 logical tests remain green;
- `crn-boot-abi` layout tests are green;
- `crn-runtime.elf64` is ELF64/x86-64/ET_EXEC with exactly two PT_LOADs;
- `crn-runtime.elf` is the ELF32 Multiboot compatibility container;
- Multiboot magic is within the first 8192 file bytes in both artifacts;
- QEMU reaches `SELF_READY` over COM1.
