use crn_core::ExecutionEvent;
use crn_types::{ExecutionId, NodeId, SimTime};

#[derive(Clone, Debug, PartialEq)]
pub enum SimEvent {
    Execution {
        execution: ExecutionId,
        event: ExecutionEvent,
    },
    NodeDown {
        node: NodeId,
    },
}

#[derive(Clone, Debug, PartialEq)]
pub struct ScheduledEvent {
    pub at: SimTime,
    pub sequence: u64,
    pub kind: SimEvent,
}

impl Eq for ScheduledEvent {}
