# v0.1-alpha.3.10 — First Reducer-Backed Bare-Metal Execution

## Goal

Prove that the freestanding ELF does more than boot hardware and advance a
runtime phase: execute one real CRN `Execution` through the authoritative
`crn-core` reducer and `crn-resources` reservation manager, run a deterministic
CPU stage body, commit it, and release all resources.

## Path exercised

```text
Execution::Created
  -> Start
Planning
  -> PlanReady(remote candidate + terminal SELF)
Ready
  -> AdvanceRoute(remote)
Reserving
  -> ReservationRejected(epoch=0)
Rerouting / epoch=1
  -> AdvanceRoute(SELF)
Reserving
  -> ResourceManager::try_reserve
  -> ReservationGranted
Running
  -> ResourceManager::activate
  -> synthetic CPU stage
  -> StageCompleted(epoch=1)
Committing
  -> CommitSucceeded(epoch=1)
Completed
  -> reducer ReleaseReservation action
  -> ResourceManager::release
```

The expected synthetic result is `0x5A0B946A7E6B9FEF`. Completion is accepted
only when:

- execution state is `Completed`;
- epoch is exactly `1` after the deliberate remote reservation rejection;
- stage 0 is committed;
- the reducer emitted `ReleaseReservation`;
- reserved execution slots are zero;
- active execution slots are zero.

## Bare-metal allocator boundary

This is the first milestone that actually executes `alloc::Vec` / `BTreeMap`
paths inside the ELF. `crn-baremetal-bridge` therefore provides a 256 KiB
monotonic bootstrap allocator. It deliberately does not reclaim memory and is
not the final CRN allocator. Its purpose is to remove any hidden libc/OS
allocator dependency while the logical execution path is being proven.

A later milestone must replace it with an allocator backed by pages selected
from the validated UEFI memory map.

## Non-goals

- no AP worker scheduling yet;
- no real model/operator stage yet;
- no remote execution in this smoke path;
- no queue-aware routing;
- no permanent allocator design.
