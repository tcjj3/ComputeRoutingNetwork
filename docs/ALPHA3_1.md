# v0.1-alpha.3.1 — Runtime Portability Split

## Why this milestone exists

CRN has two first-class runtime families:

- **Bare-metal** dedicated hardware: UEFI loader -> freestanding ELF -> direct hardware ownership.
- **Hosted** nodes: Linux/Windows (and later mobile hosted runtimes) provide OS services around the same CRN core.

The core must not accidentally become a Linux service implementation.

## Changes

- `crn-types` is `#![no_std]`.
- `crn-core`, `crn-planner` and `crn-resources` are `#![no_std]` + `alloc`.
- `crn-resources` uses `alloc::collections::BTreeMap` rather than `std::collections::HashMap`.
- `crn-runtime-core` is a new platform-neutral shell with no OS API.
- `crn-simulator` intentionally remains a hosted `std` crate.
- `llm.asm` is pinned as the x86-64 bare-metal substrate/reference instead of reimplementing UEFI/ELF/SMP/network/GPU bring-up.

## Correctness boundary

No CRN logical invariant changes in alpha.3.1. The existing alpha.3 reservation,
epoch and failover behavior must remain byte-for-byte semantically equivalent.
This milestone only changes where platform dependencies are allowed to exist.

## Validation on the Rust 1.63 test host

```bash
cargo check -p crn-types -p crn-core -p crn-resources -p crn-planner -p crn-runtime-core
cargo test --workspace
```

The first command is significant because all listed libraries declare `no_std`;
ordinary accidental uses of `std` become compile errors even though the check is
performed on the host target.

A real freestanding ELF link test is the next bare-metal integration slice after
the portable core boundary is green.
