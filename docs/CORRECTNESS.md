# Correctness Model

## Safety

- Old epochs never commit.
- Committed progress never regresses.
- Terminal executions never resume.
- A logical stage commits at most once.
- SELF never recursively routes.
- Reserved + active resource usage never exceeds authoritative node capacity.
- Stale/terminal reservation grants cannot leak capacity.

## Liveness

- Every remote lease wait has a finite deadline.
- Every active route eventually succeeds or is invalidated.
- Exhausted fallback snapshots trigger replanning rather than immediate terminal failure.
- Structural failure is distinct from temporary contention.
- Reservation rejection advances fallback routing rather than directly failing the execution.

## Efficiency (non-correctness)

Optimization quality may be poor without violating correctness. Future releases will measure route churn, reservation amplification, queue prediction error, object locality, and pipeline utilization independently of safety.
