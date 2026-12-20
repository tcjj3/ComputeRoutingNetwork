# CRN Core Invariants

1. **Execution outlives Route.** Route loss does not directly imply execution failure.
2. **Old epochs never commit.** Only events carrying the current execution epoch may advance commit state.
3. **Epoch is monotonic.** Route invalidation advances it; it never decreases.
4. **Terminal means terminal.** `Completed` and `Failed` executions never resume.
5. **SELF is terminal routing semantics, not localhost.** It is appended after ordinary node candidates and never recursively routes to itself.
6. **No remote wait is unbounded.** Every lease/reservation wait must have a finite deadline.
7. **Membership/planning is advisory; reservation is authoritative.** A planned route may still be rejected at execution time.
8. **Optimization failure is not execution failure.** Planner unavailability or suboptimality may delay work but must not masquerade as structural infeasibility.
9. **Committed progress never regresses.** A committed stage cannot be uncommitted by a later stale event.
10. **Physical duplication may occur; logical authority is singular.** Multiple physical attempts may exist during failover, but only the current epoch may commit.

11. **Authoritative capacity never oversubscribes.** Reserved plus active resource usage must never exceed a node resource pool's configured capacity.
12. **Reservation rejection is not execution failure.** Contention invalidates the attempted route; the execution advances to fallback/replan semantics.
13. **Ignored reservation grants are cleaned up.** A stale or terminal `ReservationGranted` event must release the node-side reservation instead of leaking capacity.

14. **Core semantics are platform-neutral.** Execution, epoch, route, planner and reservation correctness must not depend on Linux, Windows, mobile OS APIs or UEFI boot services.
