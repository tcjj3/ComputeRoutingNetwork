use crn_types::{Epoch, ExecutionId, LeaseId, RouteId, SimTime};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LeaseState {
    Pending,
    Active,
    Expired,
    Revoked,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Lease {
    pub id: LeaseId,
    pub execution_id: ExecutionId,
    pub route_id: RouteId,
    pub epoch: Epoch,
    pub issued_at: SimTime,
    pub ack_deadline: SimTime,
    pub expires_at: SimTime,
    pub state: LeaseState,
}
