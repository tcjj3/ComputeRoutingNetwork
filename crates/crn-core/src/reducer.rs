use alloc::{vec, vec::Vec};
use crn_types::{Epoch, RouteTarget, StageId};
use crate::{
    Action, Execution, ExecutionEvent, ExecutionState, JournalRecord, NextRoute, PlanError,
    RouteFailure, TerminalFailure, TransitionError,
};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum EventDisposition {
    Applied,
    IgnoredStale,
    IgnoredIrrelevant,
    IgnoredTerminal,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TransitionOutcome {
    pub disposition: EventDisposition,
    pub actions: Vec<Action>,
}

fn applied(actions: Vec<Action>) -> TransitionOutcome {
    TransitionOutcome {
        disposition: EventDisposition::Applied,
        actions,
    }
}

fn ignored(disposition: EventDisposition, actions: Vec<Action>) -> TransitionOutcome {
    TransitionOutcome { disposition, actions }
}

fn cleanup_granted_reservation(
    execution: &Execution,
    event: &ExecutionEvent,
) -> Vec<Action> {
    match event.granted_reservation() {
        Some(reservation) => vec![Action::ReleaseReservation {
            execution: execution.id,
            reservation,
        }],
        None => Vec::new(),
    }
}

fn stale(execution: &Execution, event: &ExecutionEvent, event_epoch: Epoch) -> TransitionOutcome {
    let mut actions = vec![Action::Journal(JournalRecord::StaleEventRejected {
        execution: execution.id,
        event_epoch,
        current_epoch: execution.epoch,
    })];
    actions.extend(cleanup_granted_reservation(execution, event));
    ignored(EventDisposition::IgnoredStale, actions)
}

fn invalidate_and_reroute(execution: &mut Execution, reason: RouteFailure) -> TransitionOutcome {
    let old_epoch = execution.epoch;
    let reservation = execution.active_reservation;
    execution.invalidate_active_route();
    execution.state = ExecutionState::Rerouting;

    let mut actions = vec![Action::Journal(JournalRecord::RouteInvalidated {
        execution: execution.id,
        old_epoch,
        new_epoch: execution.epoch,
        reason,
    })];
    if let Some(reservation) = reservation {
        actions.push(Action::ReleaseReservation {
            execution: execution.id,
            reservation,
        });
    }
    actions.push(Action::AdvanceRoute {
        execution: execution.id,
    });
    applied(actions)
}

pub fn apply_event(
    execution: &mut Execution,
    event: ExecutionEvent,
) -> Result<TransitionOutcome, TransitionError> {
    if execution.state.is_terminal() {
        let actions = cleanup_granted_reservation(execution, &event);
        return Ok(ignored(EventDisposition::IgnoredTerminal, actions));
    }

    let event_name = event.name();

    if let Some(event_epoch) = event.epoch() {
        if event_epoch != execution.epoch {
            return Ok(stale(execution, &event, event_epoch));
        }
    }

    let outcome = match (execution.state, event) {
        (ExecutionState::Created, ExecutionEvent::Start) => {
            execution.state = ExecutionState::Planning;
            applied(vec![
                Action::Journal(JournalRecord::ExecutionStarted {
                    execution: execution.id,
                }),
                Action::RequestPlan {
                    execution: execution.id,
                    stage: execution.current_stage,
                },
            ])
        }

        (
            ExecutionState::Planning | ExecutionState::Rerouting,
            ExecutionEvent::PlanReady { routes },
        ) => {
            execution.routes = Some(routes);
            execution.state = ExecutionState::Ready;
            applied(vec![
                Action::Journal(JournalRecord::PlanInstalled {
                    execution: execution.id,
                    epoch: execution.epoch,
                }),
                Action::AdvanceRoute {
                    execution: execution.id,
                },
            ])
        }

        (
            ExecutionState::Planning | ExecutionState::Rerouting,
            ExecutionEvent::PlanFailed { reason },
        ) => match reason {
            PlanError::NoFeasibleRoute => {
                execution.state = ExecutionState::Failed;
                execution.terminal_failure = Some(TerminalFailure::NoFeasibleRoute);
                applied(vec![Action::Journal(JournalRecord::ExecutionFailed {
                    execution: execution.id,
                    reason: TerminalFailure::NoFeasibleRoute,
                })])
            }
            PlanError::InvalidGraph => {
                execution.state = ExecutionState::Failed;
                execution.terminal_failure = Some(TerminalFailure::InvalidExecutionGraph);
                applied(vec![Action::Journal(JournalRecord::ExecutionFailed {
                    execution: execution.id,
                    reason: TerminalFailure::InvalidExecutionGraph,
                })])
            }
            PlanError::PlannerUnavailable | PlanError::InternalError => {
                return Err(TransitionError::PlannerInfrastructureFailure);
            }
        },

        (ExecutionState::Ready | ExecutionState::Rerouting, ExecutionEvent::AdvanceRoute) => {
            let next = execution
                .routes
                .as_mut()
                .ok_or(TransitionError::InvariantViolation(
                    "route set missing while advancing route",
                ))?
                .next();

            match next {
                NextRoute::Candidate(candidate) => {
                    execution.active_route = Some(candidate.id);
                    execution.active_target = Some(candidate.target);
                    execution.state = ExecutionState::Reserving;
                    applied(vec![
                        Action::Journal(JournalRecord::RouteSelected {
                            execution: execution.id,
                            route: candidate.id,
                            epoch: execution.epoch,
                        }),
                        Action::RequestReservation {
                            execution: execution.id,
                            stage: execution.current_stage,
                            route: candidate.id,
                            target: candidate.target,
                            epoch: execution.epoch,
                        },
                    ])
                }
                NextRoute::Exhausted => {
                    execution.routes = None;
                    execution.state = ExecutionState::Planning;
                    applied(vec![Action::RequestPlan {
                        execution: execution.id,
                        stage: execution.current_stage,
                    }])
                }
            }
        }

        (
            ExecutionState::Reserving,
            ExecutionEvent::ReservationGranted { reservation, lease },
        ) => {
            if Some(lease.route_id) != execution.active_route {
                ignored(
                    EventDisposition::IgnoredStale,
                    vec![Action::ReleaseReservation {
                        execution: execution.id,
                        reservation,
                    }],
                )
            } else {
                let route = execution.active_route.expect("active route checked above");
                let target = execution
                    .active_target
                    .expect("reserving state requires active target");
                execution.active_reservation = Some(reservation);
                execution.active_lease = Some(lease);
                execution.state = ExecutionState::Running;
                applied(vec![
                    Action::Journal(JournalRecord::StageStarted {
                        execution: execution.id,
                        stage: execution.current_stage,
                        epoch: execution.epoch,
                    }),
                    Action::StartStage {
                        execution: execution.id,
                        stage: execution.current_stage,
                        route,
                        target,
                        reservation,
                        epoch: execution.epoch,
                    },
                ])
            }
        }

        (
            ExecutionState::Reserving,
            ExecutionEvent::ReservationRejected { route, epoch: _ },
        ) => {
            if Some(route) != execution.active_route {
                ignored(EventDisposition::IgnoredStale, Vec::new())
            } else {
                invalidate_and_reroute(execution, RouteFailure::ResourceBusy)
            }
        }

        (
            ExecutionState::Running,
            ExecutionEvent::ReservationRejected { .. },
        ) => ignored(EventDisposition::IgnoredStale, Vec::new()),

        (
            ExecutionState::Reserving | ExecutionState::Running,
            ExecutionEvent::LeaseTimeout { route, epoch: _ },
        )
        | (
            ExecutionState::Reserving | ExecutionState::Running,
            ExecutionEvent::LeaseExpired { route, epoch: _ },
        ) => {
            if Some(route) != execution.active_route {
                ignored(EventDisposition::IgnoredStale, Vec::new())
            } else {
                invalidate_and_reroute(execution, RouteFailure::LeaseExpired)
            }
        }

        (
            ExecutionState::Reserving | ExecutionState::Running,
            ExecutionEvent::NodeLost { node },
        ) => match execution.active_target {
            Some(RouteTarget::Node(active)) if active == node => {
                invalidate_and_reroute(execution, RouteFailure::NodeUnavailable)
            }
            _ => ignored(EventDisposition::IgnoredIrrelevant, Vec::new()),
        },

        (
            ExecutionState::Running,
            ExecutionEvent::StageCompleted { stage, route, epoch },
        ) => {
            if Some(route) != execution.active_route {
                ignored(EventDisposition::IgnoredStale, Vec::new())
            } else if stage != execution.current_stage {
                return Err(TransitionError::InvariantViolation("completed wrong stage"));
            } else {
                execution.state = ExecutionState::Committing;
                applied(vec![
                    Action::Journal(JournalRecord::StageComputed {
                        execution: execution.id,
                        stage,
                        epoch,
                    }),
                    Action::RequestCommit {
                        execution: execution.id,
                        stage,
                        epoch,
                    },
                ])
            }
        }

        (ExecutionState::Committing, ExecutionEvent::NodeLost { .. }) => {
            ignored(EventDisposition::IgnoredIrrelevant, Vec::new())
        }

        (_, ExecutionEvent::NodeLost { .. }) => {
            ignored(EventDisposition::IgnoredIrrelevant, Vec::new())
        }

        (
            ExecutionState::Committing,
            ExecutionEvent::CommitSucceeded { stage, epoch },
        ) => {
            if stage != execution.current_stage {
                return Err(TransitionError::InvariantViolation("committed wrong stage"));
            }

            let reservation = execution.active_reservation;
            execution.last_committed_stage = Some(stage);
            execution.active_route = None;
            execution.active_target = None;
            execution.active_reservation = None;
            execution.active_lease = None;

            let mut actions = vec![Action::Journal(JournalRecord::StageCommitted {
                execution: execution.id,
                stage,
                epoch,
            })];

            if let Some(reservation) = reservation {
                actions.push(Action::ReleaseReservation {
                    execution: execution.id,
                    reservation,
                });
            }

            let next = stage.0 + 1;
            if next >= execution.stage_count {
                execution.state = ExecutionState::Completed;
                actions.push(Action::Journal(JournalRecord::ExecutionCompleted {
                    execution: execution.id,
                    epoch: execution.epoch,
                }));
            } else {
                execution.current_stage = StageId(next);
                execution.routes = None;
                execution.state = ExecutionState::Planning;
                actions.push(Action::RequestPlan {
                    execution: execution.id,
                    stage: execution.current_stage,
                });
            }

            applied(actions)
        }

        (_, other) => {
            return Err(TransitionError::IllegalTransition {
                state: execution.state,
                event: other.name(),
            });
        }
    };

    execution.validate()?;
    debug_assert!(!event_name.is_empty());
    Ok(outcome)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crn_types::{
        Cost, ExecutionId, LeaseId, NodeId, ReservationId, ReservationRef, RouteId, SimTime,
    };
    use crate::{Lease, LeaseState, RouteCandidate, RouteSet};

    fn route_set() -> RouteSet {
        RouteSet::new(
            vec![RouteCandidate {
                id: RouteId(1),
                target: RouteTarget::Node(NodeId(10)),
                cost: Cost(1.0),
            }],
            Some(RouteCandidate {
                id: RouteId(99),
                target: RouteTarget::Self_,
                cost: Cost(0.0),
            }),
        )
    }

    fn lease(epoch: Epoch) -> Lease {
        Lease {
            id: LeaseId(7),
            execution_id: ExecutionId(1),
            route_id: RouteId(1),
            epoch,
            issued_at: SimTime(0),
            ack_deadline: SimTime(10),
            expires_at: SimTime(100),
            state: LeaseState::Active,
        }
    }

    fn reservation() -> ReservationRef {
        ReservationRef {
            id: ReservationId(9),
            node: NodeId(10),
        }
    }

    #[test]
    fn stale_epoch_never_commits() {
        let mut e = Execution::new(ExecutionId(1), 1);
        apply_event(&mut e, ExecutionEvent::Start).unwrap();
        apply_event(
            &mut e,
            ExecutionEvent::PlanReady {
                routes: route_set(),
            },
        )
        .unwrap();
        apply_event(&mut e, ExecutionEvent::AdvanceRoute).unwrap();
        apply_event(
            &mut e,
            ExecutionEvent::ReservationGranted {
                reservation: reservation(),
                lease: lease(Epoch(0)),
            },
        )
        .unwrap();

        apply_event(&mut e, ExecutionEvent::NodeLost { node: NodeId(10) }).unwrap();
        assert_eq!(e.epoch, Epoch(1));

        let out = apply_event(
            &mut e,
            ExecutionEvent::StageCompleted {
                stage: StageId(0),
                route: RouteId(1),
                epoch: Epoch(0),
            },
        )
        .unwrap();

        assert_eq!(out.disposition, EventDisposition::IgnoredStale);
        assert_eq!(e.last_committed_stage, None);
    }

    #[test]
    fn terminal_execution_never_resurrects() {
        let mut e = Execution::new(ExecutionId(1), 1);
        e.state = ExecutionState::Completed;
        let out = apply_event(&mut e, ExecutionEvent::Start).unwrap();
        assert_eq!(out.disposition, EventDisposition::IgnoredTerminal);
        assert_eq!(e.state, ExecutionState::Completed);
    }

    #[test]
    fn late_reservation_grant_is_released_when_stale() {
        let mut e = Execution::new(ExecutionId(1), 1);
        apply_event(&mut e, ExecutionEvent::Start).unwrap();
        apply_event(
            &mut e,
            ExecutionEvent::PlanReady {
                routes: route_set(),
            },
        )
        .unwrap();
        apply_event(&mut e, ExecutionEvent::AdvanceRoute).unwrap();
        e.epoch = Epoch(1);

        let out = apply_event(
            &mut e,
            ExecutionEvent::ReservationGranted {
                reservation: reservation(),
                lease: lease(Epoch(0)),
            },
        )
        .unwrap();

        assert_eq!(out.disposition, EventDisposition::IgnoredStale);
        assert!(out.actions.iter().any(|action| matches!(
            action,
            Action::ReleaseReservation { reservation: r, .. } if *r == reservation()
        )));
    }
}
