# v0.1-alpha.3.9 — Rust Runtime Core Inside the Bare-Metal ELF

## Goal

Make the already-`no_std` `crn-runtime-core` part of the actual freestanding
ELF, instead of keeping the CRN state machine beside an assembly-only hardware
smoke runtime.

## Boundary

- Assembly still owns early boot, IDT, paging, ACPI/PCIe, SMP and NIC drivers.
- The new `crn-baremetal-bridge` is a tiny C-ABI static library.
- Authoritative runtime phase and local NodeId live in `crn-runtime-core`.
- `SELF_READY` is marked after local CPU/SMP bring-up.
- `CONTROL_READY` is marked after the L2 CRN peer handshake.
- `ROUTABLE` is marked only after routed IPv4/UDP JOIN succeeds.
- Failure of remote networking still leaves the node in `SELF_READY`.

This milestone deliberately does **not** move drivers into Rust and does not yet
run a real `Execution` through the reducer. The next integration step can do
that without changing the platform substrate again.
