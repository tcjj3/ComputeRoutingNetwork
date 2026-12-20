# v0.1-alpha.2

This milestone removes externally supplied RouteSets from normal simulator execution.

## Added

- `crn-planner` deterministic greedy planner;
- node/static link/stage planning profiles;
- feasibility filtering before costing;
- compute + transfer + risk cost breakdown;
- stable deterministic RouteId derivation;
- SELF appended as terminal fallback, never cost-sorted with ordinary routes;
- NodeDown simulator event that changes the cluster snapshot before membership loss is delivered;
- automatic planning in `Simulator::handle_action(Action::RequestPlan)`.

## Core cleanup

RouteSet cursor advancement moved into `crn-core` reducer through `ExecutionEvent::AdvanceRoute`.
The simulator now only requests route advancement; it no longer mutates logical route progress itself.

## Expected test count

`cargo test --workspace` should run 12 unit/integration-style tests across `crn-core`, `crn-planner`, and `crn-simulator`, plus empty doc-test suites.
