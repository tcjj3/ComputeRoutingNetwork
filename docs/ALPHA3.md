# v0.1-alpha.3 — Atomic Reservation + Concurrent Executions

## Goal

Make resource ownership authoritative and testable under concurrency.

Planner output is a snapshot-based suggestion. `crn-resources::ResourceManager::try_reserve` is the field authority for a node. The check and accounting mutation happen in one operation, so concurrent logical requests cannot oversubscribe the configured pool.

## Reservation lifecycle

Alpha.3 models:

`Reserved -> Active -> Released`

and node failure may produce:

`Reserved/Active -> Revoked`

Released and revoked reservations are terminal and idempotent cleanup does not consume capacity twice.

## Execution integration

The reducer requests a reservation when a route is selected. A granted reservation is stored alongside the active lease. Route invalidation emits cleanup for any active reservation before advancing to the fallback route. Commit also emits cleanup.

A late `ReservationGranted` event is special: epoch fencing still rejects it, but the reducer also emits `ReleaseReservation` so a stale control-plane message cannot leak authoritative node resources.

## Alpha.3 non-goals

- queue-aware route cost;
- retry/backoff policy;
- reservation activation deadlines;
- overcommit;
- preemption;
- bandwidth reservations;
- multiple resource classes beyond the abstract compute/memory/slot vector.

Those remain later milestones. Alpha.3 exists to prove resource safety first.
