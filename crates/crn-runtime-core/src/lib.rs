#![no_std]

//! Platform-neutral CRN runtime shell.
//!
//! This crate deliberately contains no operating-system API. Hosted Linux/Windows
//! runtimes and the freestanding ELF runtime are expected to provide clocks,
//! transports, storage and execution backends around this core.

use crn_types::NodeId;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RuntimePhase {
    Bootstrap,
    SelfReady,
    ControlReady,
    Routable,
    Draining,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct RuntimeIdentity {
    pub local_node: NodeId,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct RuntimeCore {
    identity: RuntimeIdentity,
    phase: RuntimePhase,
}

impl RuntimeCore {
    #[inline(always)]
    pub const fn new(local_node: NodeId) -> Self {
        Self {
            identity: RuntimeIdentity { local_node },
            phase: RuntimePhase::Bootstrap,
        }
    }

    #[inline(always)]
    pub const fn identity(&self) -> RuntimeIdentity {
        self.identity
    }

    #[inline(always)]
    pub const fn phase(&self) -> RuntimePhase {
        self.phase
    }

    #[inline(always)]
    pub fn bind_local_node(&mut self, local_node: NodeId) {
        self.identity = RuntimeIdentity { local_node };
    }

    #[inline(always)]
    pub fn mark_self_ready(&mut self) {
        self.phase = RuntimePhase::SelfReady;
    }

    #[inline(always)]
    pub fn mark_control_ready(&mut self) {
        self.phase = RuntimePhase::ControlReady;
    }

    #[inline(always)]
    pub fn mark_routable(&mut self) {
        self.phase = RuntimePhase::Routable;
    }

    #[inline(always)]
    pub fn begin_drain(&mut self) {
        self.phase = RuntimePhase::Draining;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn runtime_phase_progression_is_platform_neutral() {
        let mut runtime = RuntimeCore::new(NodeId(7));
        assert_eq!(runtime.phase(), RuntimePhase::Bootstrap);
        runtime.bind_local_node(NodeId(9));
        assert_eq!(runtime.identity().local_node, NodeId(9));
        runtime.mark_self_ready();
        assert_eq!(runtime.phase(), RuntimePhase::SelfReady);
        runtime.mark_control_ready();
        assert_eq!(runtime.phase(), RuntimePhase::ControlReady);
        runtime.mark_routable();
        assert_eq!(runtime.phase(), RuntimePhase::Routable);
        runtime.begin_drain();
        assert_eq!(runtime.phase(), RuntimePhase::Draining);
    }
}
