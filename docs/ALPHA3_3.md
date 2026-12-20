# v0.1-alpha.3.3 — Native UEFI -> CRN ELF handoff

## Goal

Prove the original dedicated-hardware execution model end-to-end without a
host operating system:

```text
firmware -> BOOTX64.EFI -> static ELF64 -> ExitBootServices -> CRN runtime
```

This milestone intentionally stops before NIC/GPU bring-up. Those substrates
already exist in the pinned `llm.asm` upstream and will be adapted after the
boot/runtime ownership boundary is stable.

## Upstream reuse

Pinned upstream:

- repository: `alesha-pro/llm.asm`
- commit: `80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5`
- license: MIT

The UEFI loader follows the proven implementation in:

- `02-baremetal-os/uefi_loader.asm`
- `02-baremetal-os/uefi_handoff.inc`
- `02-baremetal-os/boot.asm`
- `02-baremetal-os/linker.ld`

Reused mechanics are deliberately limited to the hardware/firmware substrate:
LoadedImage/SimpleFileSystem discovery, ELF64 `PT_LOAD`, fixed physical ELF
placement, ACPI RSDP discovery, final memory-map acquisition, stale-key
`ExitBootServices` retry, and the 64-bit jump contract.

Removed upstream-specific policy:

- `.asmbin` model loading
- model chunking
- Qwen/context RAM calculations
- synthesized Multiboot info on the native UEFI path
- OpenAI/Web UI behavior

## Runtime ownership

After successful `ExitBootServices`, `crn_entry64`:

1. disables interrupts;
2. abandons the firmware stack;
3. rebuilds CRN-owned 0..1 GiB identity page tables;
4. switches CR3;
5. loads the CRN GDT;
6. validates CRN BootInfo v1;
7. emits the milestone over COM1;
8. halts in `SELF_READY`.

Expected UEFI serial output:

```text
CRN UEFI loader alive
kernel=CRN/RUNTIME.ELF loaded
ExitBootServices -> CRN ELF
CRN bare-metal runtime alive
runtime=ELF64 freestanding
handoff=uefi-crn-bootinfo-v1
boot_services=exited
paging=crn-private
SELF_READY
```

## Build and smoke test

```bash
./scripts/check-alpha3.3.sh
sudo apt install ovmf qemu-system-x86
./scripts/run-uefi-qemu.sh
```

`Ctrl+C` is expected after `SELF_READY`; the runtime intentionally halts rather
than returning to firmware.

## Verified execution

The external Debian/QEMU+OVMF test reached `SELF_READY` after `ExitBootServices` and the CRN-private CR3 transition.
