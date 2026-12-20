use crn_types::{Epoch, NodeId, ReservationRef, RouteId, StageId};
use crate::{Lease, PlanError, RouteSet};

#[derive(Clone, Debug, PartialEq)]
pub enum ExecutionEvent {
    Start,
    PlanReady { routes: RouteSet },
    PlanFailed { reason: PlanError },
    AdvanceRoute,
    ReservationGranted { reservation: ReservationRef, lease: Lease },
    ReservationRejected { route: RouteId, epoch: Epoch },
    LeaseTimeout { route: RouteId, epoch: Epoch },
    LeaseExpired { route: RouteId, epoch: Epoch },
    NodeLost { node: NodeId },
    StageCompleted { stage: StageId, route: RouteId, epoch: Epoch },
    CommitSucceeded { stage: StageId, epoch: Epoch },
}

impl ExecutionEvent {
    pub fn name(&self) -> &'static str {
        match self {
            Self::Start => "Start",
            Self::PlanReady { .. } => "PlanReady",
            Self::PlanFailed { .. } => "PlanFailed",
            Self::AdvanceRoute => "AdvanceRoute",
            Self::ReservationGranted { .. } => "ReservationGranted",
            Self::ReservationRejected { .. } => "ReservationRejected",
            Self::LeaseTimeout { .. } => "LeaseTimeout",
            Self::LeaseExpired { .. } => "LeaseExpired",
            Self::NodeLost { .. } => "NodeLost",
            Self::StageCompleted { .. } => "StageCompleted",
            Self::CommitSucceeded { .. } => "CommitSucceeded",
        }
    }

    pub fn epoch(&self) -> Option<Epoch> {
        match self {
            Self::ReservationGranted { lease, .. } => Some(lease.epoch),
            Self::ReservationRejected { epoch, .. }
            | Self::LeaseTimeout { epoch, .. }
            | Self::LeaseExpired { epoch, .. }
            | Self::StageCompleted { epoch, .. }
            | Self::CommitSucceeded { epoch, .. } => Some(*epoch),
            _ => None,
        }
    }

    pub fn granted_reservation(&self) -> Option<ReservationRef> {
        match self {
            Self::ReservationGranted { reservation, .. } => Some(*reservation),
            _ => None,
        }
    }
}
