use std::collections::HashMap;

use crn_core::{
    apply_event, Action, EventDisposition, Execution, ExecutionEvent, Lease, LeaseState, PlanError,
};
use crn_planner::{
    ClusterSnapshot, GreedyPlanner, NodeState, PlanOutcome, PlanPolicy, PlanRequest, StageProfile,
};
use crn_resources::{ResourceCapacity, ResourceManager, ResourceRequest};
use crn_types::{
    ExecutionId, LeaseId, NodeId, ReservationId, ReservationRef, RouteTarget, SimTime, StageId,
};

use crate::{EventQueue, SimClock, SimEvent};

#[derive(Default, Debug)]
pub struct SimulationMetrics {
    pub events: u64,
    pub stale_events: u64,
    pub completed: u64,
    pub plans: u64,
    pub reservation_attempts: u64,
    pub reservation_grants: u64,
    pub reservation_rejections: u64,
}

pub struct Simulator {
    pub clock: SimClock,
    pub queue: EventQueue,
    pub executions: HashMap<ExecutionId, Execution>,
    pub metrics: SimulationMetrics,
    pub cluster: ClusterSnapshot,
    pub policy: PlanPolicy,
    pub resources: HashMap<NodeId, ResourceManager>,
    planner: GreedyPlanner,
    stages: HashMap<(ExecutionId, StageId), StageProfile>,
    origins: HashMap<ExecutionId, NodeId>,
    next_lease_id: u128,
    next_reservation_id: u128,
}

impl Default for Simulator {
    fn default() -> Self {
        Self {
            clock: SimClock::default(),
            queue: EventQueue::default(),
            executions: HashMap::new(),
            metrics: SimulationMetrics::default(),
            cluster: ClusterSnapshot::default(),
            policy: PlanPolicy::default(),
            resources: HashMap::new(),
            planner: GreedyPlanner,
            stages: HashMap::new(),
            origins: HashMap::new(),
            next_lease_id: 1,
            next_reservation_id: 1,
        }
    }
}

impl Simulator {
    pub fn insert_execution(&mut self, execution: Execution) {
        self.executions.insert(execution.id, execution);
    }

    pub fn set_origin(&mut self, execution: ExecutionId, origin: NodeId) {
        self.origins.insert(execution, origin);
    }

    pub fn insert_stage(&mut self, execution: ExecutionId, stage: StageProfile) {
        self.stages.insert((execution, stage.id), stage);
    }

    pub fn set_node_resources(&mut self, node: NodeId, capacity: ResourceCapacity) {
        self.resources
            .insert(node, ResourceManager::new(node, capacity));
        self.refresh_cluster_available_memory(node);
    }

    pub fn schedule_execution_event(
        &mut self,
        at: SimTime,
        execution: ExecutionId,
        event: ExecutionEvent,
    ) {
        self.queue
            .schedule(at, SimEvent::Execution { execution, event });
    }

    pub fn schedule_node_down(&mut self, at: SimTime, node: NodeId) {
        self.queue.schedule(at, SimEvent::NodeDown { node });
    }

    pub fn run(&mut self) {
        while let Some(scheduled) = self.queue.pop() {
            self.clock.advance_to(scheduled.at);
            self.metrics.events += 1;
            match scheduled.kind {
                SimEvent::Execution { execution, event } => {
                    self.apply_execution_event(execution, event)
                }
                SimEvent::NodeDown { node } => self.apply_node_down(node),
            }
        }
    }

    fn apply_node_down(&mut self, node: NodeId) {
        if let Some(profile) = self.cluster.node_mut(node) {
            profile.state = NodeState::Dead;
        }

        if let Some(manager) = self.resources.get_mut(&node) {
            manager
                .revoke_all()
                .expect("node-down reservation revoke must preserve accounting");
        }
        self.refresh_cluster_available_memory(node);

        let executions: Vec<ExecutionId> = self.executions.keys().copied().collect();
        for execution in executions {
            self.schedule_execution_event(
                self.clock.now(),
                execution,
                ExecutionEvent::NodeLost { node },
            );
        }
    }

    fn apply_execution_event(&mut self, execution_id: ExecutionId, event: ExecutionEvent) {
        let outcome = {
            let execution = self
                .executions
                .get_mut(&execution_id)
                .expect("execution not found");
            apply_event(execution, event).expect("simulation transition must be legal")
        };

        if outcome.disposition == EventDisposition::IgnoredStale {
            self.metrics.stale_events += 1;
        }

        for action in outcome.actions {
            self.handle_action(action);
        }

        self.metrics.completed = self
            .executions
            .values()
            .filter(|execution| execution.state == crn_core::ExecutionState::Completed)
            .count() as u64;
    }

    fn handle_action(&mut self, action: Action) {
        match action {
            Action::AdvanceRoute { execution } => {
                self.schedule_execution_event(
                    self.clock.now(),
                    execution,
                    ExecutionEvent::AdvanceRoute,
                );
            }

            Action::RequestReservation {
                execution,
                stage,
                route,
                target,
                epoch,
            } => {
                self.metrics.reservation_attempts += 1;
                let node = match self.physical_node(execution, target) {
                    Some(node) => node,
                    None => {
                        self.metrics.reservation_rejections += 1;
                        self.schedule_execution_event(
                            SimTime(self.clock.now().0 + 1),
                            execution,
                            ExecutionEvent::ReservationRejected { route, epoch },
                        );
                        return;
                    }
                };

                let target_alive = matches!(
                    self.cluster.node(node),
                    Some(profile) if profile.state == NodeState::Alive
                );
                if !target_alive {
                    self.metrics.reservation_rejections += 1;
                    self.schedule_execution_event(
                        SimTime(self.clock.now().0 + 1),
                        execution,
                        ExecutionEvent::ReservationRejected { route, epoch },
                    );
                    return;
                }

                self.ensure_resource_manager(node);
                let memory = self
                    .stages
                    .get(&(execution, stage))
                    .unwrap_or_else(|| {
                        panic!("missing stage profile for {:?} {:?}", execution, stage)
                    })
                    .memory;
                let request = ResourceRequest {
                    compute_units: 1,
                    memory_units: memory,
                    execution_slots: 1,
                };
                let reservation_id = ReservationId(self.next_reservation_id);
                self.next_reservation_id += 1;

                let result = self
                    .resources
                    .get_mut(&node)
                    .expect("resource manager ensured above")
                    .try_reserve(reservation_id, execution, stage, route, epoch, request);

                match result {
                    Ok(reservation) => {
                        self.metrics.reservation_grants += 1;
                        self.refresh_cluster_available_memory(node);

                        let id = LeaseId(self.next_lease_id);
                        self.next_lease_id += 1;
                        let now = self.clock.now();
                        let lease = Lease {
                            id,
                            execution_id: execution,
                            route_id: route,
                            epoch,
                            issued_at: now,
                            ack_deadline: SimTime(now.0 + 10),
                            expires_at: SimTime(now.0 + 100),
                            state: LeaseState::Active,
                        };
                        self.schedule_execution_event(
                            SimTime(now.0 + 1),
                            execution,
                            ExecutionEvent::ReservationGranted { reservation, lease },
                        );
                    }
                    Err(_) => {
                        self.metrics.reservation_rejections += 1;
                        self.schedule_execution_event(
                            SimTime(self.clock.now().0 + 1),
                            execution,
                            ExecutionEvent::ReservationRejected { route, epoch },
                        );
                    }
                }
            }

            Action::StartStage {
                execution,
                stage,
                route,
                reservation,
                epoch,
                ..
            } => {
                self.activate_reservation(reservation);
                self.schedule_execution_event(
                    SimTime(self.clock.now().0 + 10),
                    execution,
                    ExecutionEvent::StageCompleted {
                        stage,
                        route,
                        epoch,
                    },
                );
            }

            Action::ReleaseReservation {
                reservation, ..
            } => {
                self.release_reservation(reservation);
            }

            Action::RequestCommit {
                execution,
                stage,
                epoch,
            } => {
                self.schedule_execution_event(
                    SimTime(self.clock.now().0 + 1),
                    execution,
                    ExecutionEvent::CommitSucceeded { stage, epoch },
                );
            }

            Action::RequestPlan { execution, stage } => {
                self.metrics.plans += 1;
                let stage_profile = self
                    .stages
                    .get(&(execution, stage))
                    .unwrap_or_else(|| {
                        panic!("missing stage profile for {:?} {:?}", execution, stage)
                    });
                let origin = *self
                    .origins
                    .get(&execution)
                    .unwrap_or_else(|| panic!("missing origin for {:?}", execution));
                let epoch = self.executions[&execution].epoch;

                let result = self
                    .planner
                    .plan(PlanRequest {
                        execution,
                        epoch,
                        stage: stage_profile,
                        origin,
                        cluster: &self.cluster,
                        policy: &self.policy,
                    })
                    .expect("planner infrastructure failure in simulator");

                let event = match result {
                    PlanOutcome::Planned(decision) => {
                        ExecutionEvent::PlanReady {
                            routes: decision.routes,
                        }
                    }
                    PlanOutcome::NoFeasibleRoute(_) => ExecutionEvent::PlanFailed {
                        reason: PlanError::NoFeasibleRoute,
                    },
                };

                self.schedule_execution_event(self.clock.now(), execution, event);
            }

            Action::Journal(_) => {}
        }
    }

    fn physical_node(&self, execution: ExecutionId, target: RouteTarget) -> Option<NodeId> {
        match target {
            RouteTarget::Node(node) => Some(node),
            RouteTarget::Self_ => self.origins.get(&execution).copied(),
        }
    }

    fn ensure_resource_manager(&mut self, node: NodeId) {
        if self.resources.contains_key(&node) {
            return;
        }

        let available_memory = self
            .cluster
            .node(node)
            .map(|profile| profile.available_memory)
            .unwrap_or(0);
        let capacity = ResourceCapacity {
            compute_units: 1,
            memory_units: available_memory,
            execution_slots: 1,
        };
        self.resources
            .insert(node, ResourceManager::new(node, capacity));
    }

    fn activate_reservation(&mut self, reservation: ReservationRef) {
        self.resources
            .get_mut(&reservation.node)
            .expect("reservation node must have resource manager")
            .activate(reservation)
            .expect("reservation activation must preserve accounting");
        self.refresh_cluster_available_memory(reservation.node);
    }

    fn release_reservation(&mut self, reservation: ReservationRef) {
        if let Some(manager) = self.resources.get_mut(&reservation.node) {
            manager
                .release(reservation)
                .expect("reservation release must preserve accounting");
            self.refresh_cluster_available_memory(reservation.node);
        }
    }

    fn refresh_cluster_available_memory(&mut self, node: NodeId) {
        let available = match self.resources.get(&node) {
            Some(manager) => manager.pool.available().memory_units,
            None => return,
        };
        if let Some(profile) = self.cluster.node_mut(node) {
            profile.available_memory = available;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crn_planner::{LinkProfile, NodeProfile};
    use crn_resources::ReservationState;
    use crn_types::{Cost, Epoch, RouteTarget};

    fn node(id: u128, compute: f64) -> NodeProfile {
        NodeProfile {
            id: NodeId(id),
            state: NodeState::Alive,
            compute_capacity: compute,
            memory_capacity: 100,
            available_memory: 100,
            failure_score: 0.0,
        }
    }

    fn link(from: u128, to: u128, latency: f64) -> LinkProfile {
        LinkProfile {
            from: NodeId(from),
            to: NodeId(to),
            latency: Cost(latency),
            bandwidth_bytes_per_cost_unit: 1000.0,
            available: true,
        }
    }

    fn stage(memory: u64) -> StageProfile {
        StageProfile {
            id: StageId(0),
            work: 1000,
            memory,
            input_bytes: 100,
        }
    }

    fn one_slot(memory: u64) -> ResourceCapacity {
        ResourceCapacity {
            compute_units: 1,
            memory_units: memory,
            execution_slots: 1,
        }
    }

    #[test]
    fn planner_automatically_builds_routes_with_self_last() {
        let execution_id = ExecutionId(1);
        let origin = NodeId(1);
        let mut sim = Simulator::default();
        sim.cluster = ClusterSnapshot {
            nodes: vec![node(1, 20.0), node(10, 100.0), node(20, 50.0)],
            links: vec![link(1, 10, 1.0), link(1, 20, 2.0)],
        };
        sim.insert_execution(Execution::new(execution_id, 1));
        sim.set_origin(execution_id, origin);
        sim.insert_stage(execution_id, stage(10));

        sim.schedule_execution_event(SimTime(0), execution_id, ExecutionEvent::Start);
        sim.run();

        let execution = &sim.executions[&execution_id];
        assert_eq!(execution.state, crn_core::ExecutionState::Completed);
        assert_eq!(sim.metrics.plans, 1);
        assert_eq!(execution.last_committed_stage, Some(StageId(0)));
        assert_eq!(sim.metrics.reservation_grants, 1);
    }

    #[test]
    fn ghost_primary_result_is_rejected_after_automatic_failover() {
        let execution_id = ExecutionId(2);
        let origin = NodeId(1);
        let primary = NodeId(10);
        let fallback = NodeId(20);

        let mut sim = Simulator::default();
        sim.cluster = ClusterSnapshot {
            nodes: vec![node(1, 10.0), node(10, 100.0), node(20, 50.0)],
            links: vec![link(1, 10, 1.0), link(1, 20, 2.0)],
        };
        sim.insert_execution(Execution::new(execution_id, 1));
        sim.set_origin(execution_id, origin);
        sim.insert_stage(execution_id, stage(10));

        let primary_route = crn_planner::stable_route_id(
            execution_id,
            StageId(0),
            Epoch(0),
            RouteTarget::Node(primary),
        );

        sim.schedule_execution_event(SimTime(0), execution_id, ExecutionEvent::Start);
        sim.schedule_node_down(SimTime(5), primary);
        sim.schedule_execution_event(
            SimTime(40),
            execution_id,
            ExecutionEvent::StageCompleted {
                stage: StageId(0),
                route: primary_route,
                epoch: Epoch(0),
            },
        );

        sim.run();

        let execution = &sim.executions[&execution_id];
        assert_eq!(execution.state, crn_core::ExecutionState::Completed);
        assert_eq!(execution.epoch, Epoch(1));
        assert_eq!(execution.last_committed_stage, Some(StageId(0)));
        assert_eq!(execution.active_target, None);
        assert!(sim.metrics.stale_events >= 1);
        assert_eq!(sim.cluster.node(primary).unwrap().state, NodeState::Dead);
        assert_eq!(sim.cluster.node(fallback).unwrap().state, NodeState::Alive);
    }

    #[test]
    fn planner_reports_terminal_no_route_only_when_self_is_also_infeasible() {
        let execution_id = ExecutionId(3);
        let origin = NodeId(1);
        let mut blocked = node(1, 20.0);
        blocked.available_memory = 5;

        let mut sim = Simulator::default();
        sim.cluster = ClusterSnapshot {
            nodes: vec![blocked],
            links: Vec::new(),
        };
        sim.insert_execution(Execution::new(execution_id, 1));
        sim.set_origin(execution_id, origin);
        sim.insert_stage(execution_id, stage(10));

        sim.schedule_execution_event(SimTime(0), execution_id, ExecutionEvent::Start);
        sim.run();

        let execution = &sim.executions[&execution_id];
        assert_eq!(execution.state, crn_core::ExecutionState::Failed);
        assert_eq!(
            execution.terminal_failure,
            Some(crn_core::TerminalFailure::NoFeasibleRoute)
        );
    }

    #[test]
    fn two_executions_one_slot_hot_redirects_second() {
        let origin = NodeId(1);
        let primary = NodeId(10);
        let fallback = NodeId(20);
        let e1 = ExecutionId(101);
        let e2 = ExecutionId(102);

        let mut sim = Simulator::default();
        sim.cluster = ClusterSnapshot {
            nodes: vec![node(1, 10.0), node(10, 100.0), node(20, 50.0)],
            links: vec![link(1, 10, 1.0), link(1, 20, 2.0)],
        };
        sim.set_node_resources(primary, one_slot(100));
        sim.set_node_resources(fallback, one_slot(100));
        sim.set_node_resources(origin, one_slot(100));

        for execution in [e1, e2] {
            sim.insert_execution(Execution::new(execution, 1));
            sim.set_origin(execution, origin);
            sim.insert_stage(execution, stage(70));
            sim.schedule_execution_event(SimTime(0), execution, ExecutionEvent::Start);
        }

        sim.run();

        assert_eq!(sim.executions[&e1].state, crn_core::ExecutionState::Completed);
        assert_eq!(sim.executions[&e2].state, crn_core::ExecutionState::Completed);
        assert!(sim.metrics.reservation_rejections >= 1);
        assert_eq!(sim.executions[&e1].epoch, Epoch(0));
        assert_eq!(sim.executions[&e2].epoch, Epoch(1));

        let primary_manager = &sim.resources[&primary];
        let fallback_manager = &sim.resources[&fallback];
        assert!(primary_manager
            .reservations()
            .any(|reservation| reservation.execution == e1));
        assert!(fallback_manager
            .reservations()
            .any(|reservation| reservation.execution == e2));
        assert_eq!(primary_manager.pool.available(), one_slot(100));
        assert_eq!(fallback_manager.pool.available(), one_slot(100));
    }

    #[test]
    fn completed_execution_leaves_no_live_reservation() {
        let execution_id = ExecutionId(201);
        let origin = NodeId(1);
        let primary = NodeId(10);
        let mut sim = Simulator::default();
        sim.cluster = ClusterSnapshot {
            nodes: vec![node(1, 10.0), node(10, 100.0)],
            links: vec![link(1, 10, 1.0)],
        };
        sim.set_node_resources(primary, one_slot(100));
        sim.set_node_resources(origin, one_slot(100));
        sim.insert_execution(Execution::new(execution_id, 1));
        sim.set_origin(execution_id, origin);
        sim.insert_stage(execution_id, stage(40));
        sim.schedule_execution_event(SimTime(0), execution_id, ExecutionEvent::Start);

        sim.run();

        let manager = &sim.resources[&primary];
        assert!(manager.reservations().all(|reservation| {
            matches!(
                reservation.state,
                ReservationState::Released | ReservationState::Revoked
            )
        }));
        assert_eq!(manager.pool.available(), one_slot(100));
    }
}
