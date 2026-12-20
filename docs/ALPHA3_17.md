# v0.1-alpha.3.17 — GA106M FWSEC descriptor discovery

## Scope

This milestone observes the real GA106M firmware layout before any secure-engine
execution.  It reuses the exact `vbios_fwsec()` implementation from the pinned
`alesha-pro/llm.asm` revision already vendored by CRN.

The hardware boundary remains the alpha.3.15 reversible PCI command gate:

1. require alpha.3.16 firmware preflight `status=0xFF, reason=0`;
2. save PCI command;
3. temporarily enable Memory Space + Bus Master;
4. copy the first 1 MiB of `BAR0 + 0x300000` to RAM;
5. call upstream `vbios_fwsec()` on the 55AA image selected by alpha.3.16;
6. validate and report parser outputs and signature metadata;
7. restore and verify the original PCI command.

No Falcon reset/start, FWSEC/GSP upload, GPU DMA, GPU page-table programming or
compute-channel creation occurs in alpha.3.17.

## Discovery outputs

`status=0xFF` means:

- alpha.3.16 preflight passed;
- PCI command enable readback passed;
- VBIOS was copied to ordinary RAM;
- upstream `vbios_fwsec()` accepted the image;
- all returned offsets are bounded;
- the descriptor is v3 and structurally sane;
- ucode/signature-selection metadata is usable;
- the original PCI command was restored.

Reported values include:

- BIT offset;
- FWSEC descriptor offset;
- stored firmware image offset;
- DMEM offset;
- interface offset within DMEM;
- descriptor size;
- ucode id;
- engine mask;
- signature-version mask;
- signature count.

## Why discovery precedes execution

The pinned upstream M1 path was developed against GA102/RTX 3090 firmware.  The
real target is GA106M `10DE:2520`.  Parsing the target's own VBIOS first prevents
CRN from assuming GA102 descriptor/signature layout when entering FWSEC.

## Commands

```bash
./scripts/check-alpha3.17.sh
./scripts/test-uefi-ga10x-fwsec-discovery-mock-qemu.sh
GPU_MOBILE_WRITE=1 ./scripts/build-ga10x-fwsec-discovery-real.sh
```
