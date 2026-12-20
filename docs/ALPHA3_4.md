# v0.1-alpha.3.4 — Bare-metal hardening

Alpha.3.3 proved the full OVMF -> BOOTX64.EFI -> ELF64 -> ExitBootServices ->
private CR3 -> `SELF_READY` path. Alpha.3.4 hardens that already-working path
before first physical-machine boot.

## Runtime fault boundary

The ELF now installs a 32-vector x86-64 exception IDT immediately after taking
its private stack/GDT and before rebuilding CR3. Exception stubs normalize CPU
error-code and no-error-code vectors into one stack layout. Fatal exceptions
print vector, RIP, error code and CR2 over COM1 and halt.

A build-time smoke path deliberately executes `UD2`:

```bash
./scripts/run-uefi-fault-qemu.sh
```

Expected report includes vector `0x6` (#UD).

## Firmware handoff hardening

The UEFI loader keeps the pinned llm.asm control flow but now adds:

- dynamic memory-map allocation below 1 GiB, growing with 16 KiB slack on
  `EFI_BUFFER_TOO_SMALL`;
- no firmware call between a successful final `GetMemoryMap` and
  `ExitBootServices`;
- ACPI RSDP signature and checksum validation before setting the BootInfo flag;
- optional GOP capture into the existing BootInfo v1 framebuffer fields.

No CRN routing semantics are added to the loader. It remains a short-lived
firmware adapter.
