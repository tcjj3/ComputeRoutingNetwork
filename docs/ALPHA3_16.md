# v0.1-alpha.3.16 — GA10x / GA106M firmware preflight

Alpha.3.16 is the boundary between the proven reversible PCI/BAR0 write gate and
FWSEC/GSP-RM bring-up. It introduces no firmware upload, DMA payload, GPU page
programming or compute channel.

The preflight temporarily enables the same PCI Command Memory Space + Bus Master
bits already proven by alpha.3.15, reads a bounded set of GA10x BAR0 state,
scans the first 1 MiB of the BAR0 PROM aperture for a valid `55 AA` image with a
`PCIR` header, then restores and verifies the original PCI command.

Hard pass mask `0xFF` means:

- candidate/config/BAR0 accepted;
- command enable readback succeeded;
- `NV_PMC_BOOT_0` sane;
- `NV_PMC_BOOT_42` architecture is Ampere `0x17`;
- VRAM size register sane;
- GSP HWCFG2 readable;
- VBIOS image + PCIR found;
- original PCI command restored.

`BADFxxxx` reads from FSP/WPR2/FSP queue state are not treated as preflight
failure. They are recorded in `priv.mask`: at this stage they describe the
privilege boundary that FWSEC/GSP bring-up must cross.

The verified T58 hardware baseline entering this milestone is:

- PCI ID `10DE:2520` (GA106M / RTX 3060 Laptop);
- BDF `0000:01:00.0`;
- BAR0 `0x81000000`, 16 MiB;
- `NV_PMC_BOOT_0 = 0xB76000A1`;
- reversible command `0x0000 -> 0x0006 -> 0x0000` passed on real hardware.

Real-hardware build:

```sh
GPU_MOBILE_WRITE=1 ./scripts/build-ga10x-preflight-real.sh
```

Only replace `\CRN\RUNTIME.ELF` on the existing ESP; the already-proven CRN
UEFI loader and firmware boot entry do not need to change.
