# v0.1-alpha.3.5 — ACPI + PCIe discovery

This milestone turns the hardened UEFI/ELF runtime into a hardware-observing
CRN node without yet enabling any device.

The discovery path is adapted from the pinned MIT-licensed `llm.asm`
`00-engine/baremetal/discovery.inc` and the 16 GiB identity-map bootstrap in
`02-baremetal-os/boot.asm`.

## Runtime path

```text
CRN BootInfo v1
  -> validated RSDP
  -> XSDT (RSDT fallback)
  -> checksum each candidate SDT
  -> locate MCFG
  -> validate MCFG allocation records
  -> mark ECAM aperture UC in CRN page tables
  -> bounded read-only PCIe enumeration
  -> COM1 samples + summary
  -> SELF_READY
```

## Safety boundary

Alpha.3.5 performs **no PCI configuration writes**. It does not size BARs,
change the PCI command register, enable bus mastering, assign resources or
start DMA. Enumeration is capped at 512 present functions; only the first 64
are printed to keep diagnostics bounded.

Summary counters identify likely future adapter targets:

- NVIDIA (`vendor == 0x10DE`)
- network controllers (`base class == 0x02`)
- display controllers (`base class == 0x03`)
- xHCI (`class/progIF == 0x0c0330`)

## QEMU discovery fixture

`./scripts/run-uefi-discovery-qemu.sh` adds an emulated e1000 NIC and qemu-xhci
controller so the class counters exercise non-zero paths without exposing any
host service.
