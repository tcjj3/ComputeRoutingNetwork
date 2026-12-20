#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ExecutionState {
    Created,
    Planning,
    Ready,
    Reserving,
    Running,
    Committing,
    Rerouting,
    Waiting,
    Recovering,
    Completed,
    Failed,
}

impl ExecutionState {
    pub fn is_terminal(self) -> bool {
        matches!(self, Self::Completed | Self::Failed)
    }
}
