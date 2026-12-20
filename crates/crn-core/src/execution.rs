use crn_types::{Epoch, ExecutionId, ReservationRef, RouteId, RouteTarget, StageId};
use crate::{ExecutionState, Lease, RouteSet, TerminalFailure, TransitionError};

#[derive(Clone, Debug, PartialEq)]
pub struct Execution {
    pub id: ExecutionId,
    pub epoch: Epoch,
    pub state: ExecutionState,
    pub current_stage: StageId,
    pub stage_count: u32,
    pub routes: Option<RouteSet>,
    pub active_route: Option<RouteId>,
    pub active_target: Option<RouteTarget>,
    pub active_reservation: Option<ReservationRef>,
    pub active_lease: Option<Lease>,
    pub last_committed_stage: Option<StageId>,
    pub terminal_failure: Option<TerminalFailure>,
}

impl Execution {
    pub fn new(id: ExecutionId, stage_count: u32) -> Self {
        assert!(stage_count > 0, "execution must contain at least one stage");
        Self {
            id,
            epoch: Epoch(0),
            state: ExecutionState::Created,
            current_stage: StageId(0),
            stage_count,
            routes: None,
            active_route: None,
            active_target: None,
            active_reservation: None,
            active_lease: None,
            last_committed_stage: None,
            terminal_failure: None,
        }
    }

    pub fn invalidate_active_route(&mut self) {
        self.epoch = Epoch(self.epoch.0.checked_add(1).expect("execution epoch overflow"));
        self.active_route = None;
        self.active_target = None;
        self.active_reservation = None;
        self.active_lease = None;
    }

    pub fn validate(&self) -> Result<(), TransitionError> {
        if self.current_stage.0 >= self.stage_count {
            return Err(TransitionError::InvariantViolation("current stage out of bounds"));
        }

        if self.state == ExecutionState::Running {
            if self.active_route.is_none()
                || self.active_target.is_none()
                || self.active_reservation.is_none()
                || self.active_lease.is_none()
            {
                return Err(TransitionError::InvariantViolation(
                    "running execution lacks active route/target/reservation/lease",
                ));
            }
        }

        if self.state.is_terminal()
            && (self.active_reservation.is_some() || self.active_lease.is_some())
        {
            return Err(TransitionError::InvariantViolation(
                "terminal execution still holds active reservation/lease",
            ));
        }

        Ok(())
    }
}
