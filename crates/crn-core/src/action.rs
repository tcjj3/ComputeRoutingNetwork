use crn_types::{Epoch, ExecutionId, ReservationRef, RouteId, RouteTarget, StageId};
use crate::JournalRecord;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Action {
    RequestPlan {
        execution: ExecutionId,
        stage: StageId,
    },
    AdvanceRoute {
        execution: ExecutionId,
    },
    RequestReservation {
        execution: ExecutionId,
        stage: StageId,
        route: RouteId,
        target: RouteTarget,
        epoch: Epoch,
    },
    StartStage {
        execution: ExecutionId,
        stage: StageId,
        route: RouteId,
        target: RouteTarget,
        reservation: ReservationRef,
        epoch: Epoch,
    },
    ReleaseReservation {
        execution: ExecutionId,
        reservation: ReservationRef,
    },
    RequestCommit {
        execution: ExecutionId,
        stage: StageId,
        epoch: Epoch,
    },
    Journal(JournalRecord),
}
