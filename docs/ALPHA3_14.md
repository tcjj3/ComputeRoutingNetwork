# v0.1-alpha.3.14 — pinned GA10x substrate primitives

Alpha.3.14 is the boundary between a proven GPU executor selection contract and
real NVIDIA hardware bring-up.

## What is real in this milestone

The CRN ELF directly links the pinned `llm.asm` implementations of:

- `r610_rpc.asm` — R610 MCTP/RPC wire encoding, validation and RM helper layouts;
- `gmmu_v2.asm` — GA10x GMMU v2 table initialization, map and walk.

They are not translated or reimplemented. `ga10x_substrate.S` calls those exact
symbols in a freestanding bare-metal self-test. The expected bitmask is `0x3`:
GMMU round-trip plus RPC wire/validate round-trip.

## What is intentionally not claimed yet

QEMU does not emulate GA10x. This milestone does **not** enable PCI Memory/Bus
Master, map BARs, upload GSP-RM, execute FWSEC, create 0xC7C0/0xC7B5 channels or
launch SM86 SASS on QEMU.

A real GA10x candidate therefore still returns `ExecutorError::Unavailable`.
The executor fallback policy remains authoritative and already proven.

## Mobile GA106 qualification

The pinned upstream PCI table lists RTX 3060 desktop IDs `2503` and `2504` but
not the common GA106M laptop/mobile IDs `2520`, `2521`, `2560`, `2561`.
Alpha.3.14 classifies those as probe state `4` (experimental GA106M candidate),
separate from state `2` (exact upstream allowlist match). This prevents a laptop
SKU from being silently treated as destructive-init validated.

## Tests

```bash
./scripts/check-alpha3.14.sh
./scripts/test-uefi-ga10x-substrate-qemu.sh
```

The expected QEMU diagnostic includes:

```text
gpu.ga10x.probe=0x0 ...
gpu.substrate.upstream=0x3 abi=0x10001
... executor=0x1
SELF_READY
```

The next hardware-gated milestone may consume the recorded NVIDIA ECAM/BDF/BAR0
facts and wrap the pinned upstream M1/M2 GSP-RM + GMMU + compute-channel path.
