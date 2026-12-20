# v0.1-alpha.3.13 — GA10x executor probe + fallback chain

## Goal

Prove that the platform-neutral `StageExecutor` boundary can host a GPU-first
backend chain before CRN performs any destructive NVIDIA initialization.

## Probe states

- `0`: no NVIDIA display function recorded by CRN PCI discovery.
- `1`: NVIDIA display function present, but its device ID is not in the pinned
  llm.asm GA10x table.
- `2`: a pinned GA10x candidate is present; real compute substrate is not yet
  initialized and the GPU executor therefore reports `Unavailable`.
- `3`: explicit `GPU_MOCK=1` regression only. The GPU executor is selected and
  computes the deterministic synthetic range through a non-hardware path.

## Executor policy

`execute_preferred()` falls back only for `Unsupported` and `Unavailable`. A
`Busy` or `Failed(code)` primary backend remains visible to the runtime instead
of silently changing execution backend. This keeps resource contention and
hardware failure distinct from absence/capability mismatch.

## Upstream reuse

The known GA10x IDs mirror the pinned MIT-licensed
`llm.asm@80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5`
`00-engine/baremetal/drivers/nvidia_ga10x/pci_ids.inc` table. The next milestone
will wrap the upstream GSP-RM/GMMU/compute-channel substrate rather than
reimplementing it.

## Safety boundary

The real alpha.3.13 hardware path is read-only. No BAR/config/MMIO writes or GPU
DMA occur. This lets the future T58 image report the actual laptop GA106 PCI ID
before CRN attempts the upstream initialization sequence.
