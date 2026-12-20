# v0.1-alpha.3.15 — GA10x reversible write gate

Alpha.3.15 is the first CRN milestone that may write NVIDIA PCI configuration.
It intentionally stops before VBIOS/FWSEC/GSP-RM/GMMU/channel bring-up.

The gate mirrors the first write in pinned `llm.asm` GA10x probe logic:

1. qualify a pinned GA10x candidate (or explicitly permitted GA106M candidate),
2. save PCI command,
3. set Memory Space + Bus Master (`orig | 0x0006`),
4. verify readback,
5. mark the first 16 MiB BAR0 aperture UC in CRN page tables,
6. read `NV_PMC_BOOT_0`,
7. restore the original PCI command,
8. verify restoration.

The reversible boundary is deliberate: a failed first hardware run can be
localized to PCI policy, ECAM/BAR mapping, command enable, MMIO fingerprint or
restore, before firmware loading is introduced.

## Probe policy

- pinned upstream GA10x state 2: eligible when `GPU_WRITE=1`;
- GA106M laptop state 4: additionally requires `GPU_MOBILE_WRITE=1`;
- QEMU uses `GPU_MOCK=1` and exercises the same write/readback/restore body on
  synthetic config/BAR memory;
- normal builds keep `GPU_WRITE=0`.

## Success status

`gpu.hwgate.status=0xF reason=0` means candidate accepted, command enable
verified, `NV_PMC_BOOT_0` sane, and original command restored.

This milestone does **not** claim real GPU compute. The next hardware phase may
begin FWSEC/GSP-RM only after this gate is observed on the target machine.
