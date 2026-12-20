# CRN Development Resume State

This document is the restart entry point for ComputeRoutingNetwork after the
2026-12-16 development suspension.

It does **not** redefine completed milestones. The authoritative milestone
boundary remains [`ALPHA3_19.md`](ALPHA3_19.md), with the broader sequence in
[`ROADMAP.md`](ROADMAP.md) and the suspension record in
[`DEVELOPMENT_PAUSE.md`](../DEVELOPMENT_PAUSE.md).

## Frozen baseline

- Resume baseline: **v0.1-alpha.3.19**
- Target hardware used for the last confirmed real-hardware result:
  **NVIDIA RTX 3060 Laptop GPU / GA106M (10DE:2520)**
- Last confirmed preparation result:
  **`PREP STATUS=FF / REASON=0`**
- The alpha.3.19 boundary includes WPR2/FRTS layout preparation, FWSEC stored
  image staging, FRTS patching and selected RSA-3K signature installation /
  verification.
- **No Falcon reset, Falcon DMA or firmware execution is part of alpha.3.19.**
- **alpha.3.20 is not completed and is not hardware-validated.**

## Before changing code

A resumed development session should first establish that the preserved
alpha.3.19 baseline still builds and that the expected non-destructive
regressions remain intact.

Repository-level checks:

```bash
cargo test --workspace
```

Milestone checks relevant to the frozen boundary:

```bash
./scripts/check-alpha3.17.sh
./scripts/check-alpha3.18.sh
./scripts/check-alpha3.19.sh
```

The QEMU/mock paths should be used to re-establish software regressions before
any target-hardware continuation.

For real-hardware work, treat the observations recorded in alpha.3.19 as the
comparison baseline rather than silently assuming a newly observed state is
equivalent.

## Resume boundary: alpha.3.20

The next development boundary begins **after** the successfully prepared
alpha.3.19 launch image.

The intended continuation is the real FWSEC/Falcon execution path: transition
from the prepared image toward Falcon reset/initialization, DMA of the required
IMEM/DMEM state, launch parameters/start, and bounded observation of the
resulting HALT/mailbox state.

This paragraph records the continuation boundary only; it does not claim that
those alpha.3.20 operations were implemented or validated before suspension.

## Evidence and provenance

The suspension evidence is preserved under
[`evidence/2026-12-16/`](../evidence/2026-12-16/).

The two screenshots document:

1. the original alpha.3.19 -> alpha.3.20 development session and the last
   confirmed hardware preparation result; and
2. the subsequent session in which the own-hardware / non-remote /
   non-exploitation scope was explicitly restated before development was
   blocked again.

See [`DEVELOPMENT_PAUSE.md`](../DEVELOPMENT_PAUSE.md) for the incident
record. These screenshots are historical evidence, not substitutes for
hardware test logs.

## Resume discipline

When development resumes:

1. Preserve alpha.3.19 as the known-good comparison point.
2. Re-run software/mock regressions before changing the hardware execution
   boundary.
3. Keep alpha.3.20 results distinct from alpha.3.19 observations.
4. Record real-hardware observations before promoting a milestone to
   completed/hardware-tested status.
5. Update `ROADMAP.md`, the relevant `ALPHA*.md` milestone document and
   this resume file together when a new hardware-tested boundary is reached.

The purpose of this file is simple: reopening the repository should be enough
to recover the technical starting point without reconstructing it from chat
history.
