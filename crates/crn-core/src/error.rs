use crate::ExecutionState;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum TerminalFailure {
    NoFeasibleRoute,
    InvalidExecutionGraph,
    IrrecoverableStateLoss,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RouteFailure {
    ConnectTimeout,
    ConnectionRefused,
    LinkLost,
    LeaseAckTimeout,
    LeaseExpired,
    LeaseRevoked,
    ResourceBusy,
    ResourceUnavailable,
    NodeUnavailable,
    ExecutionRejected,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PlanError {
    NoFeasibleRoute,
    PlannerUnavailable,
    InvalidGraph,
    InternalError,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum TransitionError {
    IllegalTransition {
        state: ExecutionState,
        event: &'static str,
    },
    InvariantViolation(&'static str),
    PlannerInfrastructureFailure,
}
