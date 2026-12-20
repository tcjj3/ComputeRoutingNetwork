use crn_types::{Epoch, ExecutionId, RouteId, StageId};
use crate::{RouteFailure, TerminalFailure};

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum JournalRecord {
    ExecutionStarted { execution: ExecutionId },
    PlanInstalled { execution: ExecutionId, epoch: Epoch },
    RouteSelected { execution: ExecutionId, route: RouteId, epoch: Epoch },
    RouteInvalidated {
        execution: ExecutionId,
        old_epoch: Epoch,
        new_epoch: Epoch,
        reason: RouteFailure,
    },
    StageStarted { execution: ExecutionId, stage: StageId, epoch: Epoch },
    StageComputed { execution: ExecutionId, stage: StageId, epoch: Epoch },
    StageCommitted { execution: ExecutionId, stage: StageId, epoch: Epoch },
    ExecutionCompleted { execution: ExecutionId, epoch: Epoch },
    ExecutionFailed { execution: ExecutionId, reason: TerminalFailure },
    StaleEventRejected { execution: ExecutionId, event_epoch: Epoch, current_epoch: Epoch },
}
