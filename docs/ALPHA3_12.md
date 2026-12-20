# v0.1-alpha.3.12 — Stage Executor Interface

Alpha.3.12 inserts the backend boundary that was intentionally missing from the
first reducer-backed execution smokes.

## Authority boundary

`crn-core` remains the owner of Execution state, epoch fencing, route authority,
reservation and commit. An executor is invoked only after the reducer has
accepted `ReservationGranted` and emitted `StartStage`. The executor cannot
commit, advance routes or mutate the epoch.

```text
Reducer authority
    | StartStage
    v
StageExecutor
    | StageOutput / ExecutorError
    v
StageCompleted or future failure event
    |
    v
Reducer authority -> Commit
```

## Portable contract

The new `crn-executor` crate is `no_std` and defines:

- `ExecutorKind` (`Cpu=1`, `Gpu=2`)
- `StageWork`
- `StageRequest` carrying ExecutionId/StageId/RouteId/Epoch
- `StageOutput` and generic executor telemetry
- `StageExecutor`

`SyntheticRange` remains the smoke work type because the already-proven CPU pool
can execute it deterministically and a future GPU executor can implement the
same logical operation for backend equivalence tests.

## Bare-metal CPU adapter

`BareMetalCpuExecutor` wraps the alpha.3.11 generation/chunk worker pool. The
underlying assembly scheduling shape remains derived from the pinned
`llm.asm/02-baremetal-os/smp.asm`; alpha.3.12 changes only the software boundary
between CRN execution authority and the hardware executor.

Expected QEMU result with four CPUs:

```text
result=0x7B099F04A36478DD
workers=4
chunks=64
executor=1
```

The remote rejection still bumps epoch 0 -> 1 before SELF dispatch, and all
reservation usage must be zero after commit.
