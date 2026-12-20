#![no_std]

extern crate alloc;

use alloc::vec::Vec;
#[cfg(test)]
use alloc::vec;
use crn_core::{RouteCandidate, RouteSet};
use crn_types::{Cost, Epoch, ExecutionId, NodeId, RouteId, RouteTarget, StageId};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum NodeState {
    Alive,
    Draining,
    Dead,
}

#[derive(Clone, Debug, PartialEq)]
pub struct NodeProfile {
    pub id: NodeId,
    pub state: NodeState,
    pub compute_capacity: f64,
    pub memory_capacity: u64,
    pub available_memory: u64,
    pub failure_score: f64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct LinkProfile {
    pub from: NodeId,
    pub to: NodeId,
    pub latency: Cost,
    pub bandwidth_bytes_per_cost_unit: f64,
    pub available: bool,
}

#[derive(Clone, Debug, Default, PartialEq)]
pub struct ClusterSnapshot {
    pub nodes: Vec<NodeProfile>,
    pub links: Vec<LinkProfile>,
}

impl ClusterSnapshot {
    pub fn node(&self, id: NodeId) -> Option<&NodeProfile> {
        self.nodes.iter().find(|node| node.id == id)
    }

    pub fn node_mut(&mut self, id: NodeId) -> Option<&mut NodeProfile> {
        self.nodes.iter_mut().find(|node| node.id == id)
    }

    pub fn link(&self, from: NodeId, to: NodeId) -> Option<&LinkProfile> {
        self.links
            .iter()
            .find(|link| link.from == from && link.to == to && link.available)
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StageProfile {
    pub id: StageId,
    pub work: u64,
    pub memory: u64,
    pub input_bytes: u64,
}

#[derive(Clone, Debug, PartialEq)]
pub struct PlanPolicy {
    pub risk_weight: f64,
    pub self_enabled: bool,
}

impl Default for PlanPolicy {
    fn default() -> Self {
        Self {
            risk_weight: 1.0,
            self_enabled: true,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RejectionReason {
    NodeDead,
    NodeDraining,
    InsufficientMemory { required: u64, available: u64 },
    NoRouteFromOrigin,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NodeRejection {
    pub node: NodeId,
    pub reason: RejectionReason,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SelfRejection {
    DisabledByPolicy,
    OriginUnavailable,
    InsufficientMemory { required: u64, available: u64 },
}

#[derive(Clone, Debug, PartialEq)]
pub struct FeasibleCandidate {
    pub node: NodeId,
    pub compute_cost: Cost,
    pub transfer_cost: Cost,
    pub risk_cost: Cost,
    pub total_cost: Cost,
}

#[derive(Clone, Debug, PartialEq)]
pub enum SelfFeasibility {
    Feasible { cost: Cost },
    Rejected(SelfRejection),
}

#[derive(Clone, Debug, PartialEq)]
pub struct PlanDecision {
    pub routes: RouteSet,
    pub feasible: Vec<FeasibleCandidate>,
    pub rejected: Vec<NodeRejection>,
    pub self_result: SelfFeasibility,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct NoFeasibleRouteEvidence {
    pub execution: ExecutionId,
    pub stage: StageId,
    pub origin: NodeId,
    pub node_rejections: Vec<NodeRejection>,
    pub self_rejection: SelfRejection,
}

#[derive(Clone, Debug, PartialEq)]
pub enum PlanOutcome {
    Planned(PlanDecision),
    NoFeasibleRoute(NoFeasibleRouteEvidence),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PlannerError {
    OriginMissing(NodeId),
    InvalidNodeProfile(NodeId),
    InvalidLinkProfile { from: NodeId, to: NodeId },
    InvalidPolicy,
    InvalidCost,
}

pub struct PlanRequest<'a> {
    pub execution: ExecutionId,
    pub epoch: Epoch,
    pub stage: &'a StageProfile,
    pub origin: NodeId,
    pub cluster: &'a ClusterSnapshot,
    pub policy: &'a PlanPolicy,
}

#[derive(Default)]
pub struct GreedyPlanner;

impl GreedyPlanner {
    pub fn plan(&self, request: PlanRequest<'_>) -> Result<PlanOutcome, PlannerError> {
        validate_policy(request.policy)?;
        let origin = request
            .cluster
            .node(request.origin)
            .ok_or(PlannerError::OriginMissing(request.origin))?;

        let mut nodes: Vec<&NodeProfile> = request.cluster.nodes.iter().collect();
        nodes.sort_by_key(|node| node.id);

        let mut feasible = Vec::new();
        let mut rejected = Vec::new();

        for node in nodes {
            match evaluate_node(&request, node)? {
                Ok(candidate) => feasible.push(candidate),
                Err(rejection) => rejected.push(rejection),
            }
        }

        feasible.sort_by(|a, b| {
            a.total_cost
                .partial_cmp(&b.total_cost)
                .expect("validated planner cost must not be NaN")
                .then_with(|| a.node.cmp(&b.node))
        });

        let self_result = evaluate_self(&request, origin)?;
        let normal_routes: Vec<RouteCandidate> = feasible
            .iter()
            .map(|candidate| RouteCandidate {
                id: stable_route_id(
                    request.execution,
                    request.stage.id,
                    request.epoch,
                    RouteTarget::Node(candidate.node),
                ),
                target: RouteTarget::Node(candidate.node),
                cost: candidate.total_cost,
            })
            .collect();

        let self_route = match self_result {
            SelfFeasibility::Feasible { cost } => Some(RouteCandidate {
                id: stable_route_id(
                    request.execution,
                    request.stage.id,
                    request.epoch,
                    RouteTarget::Self_,
                ),
                target: RouteTarget::Self_,
                cost,
            }),
            SelfFeasibility::Rejected(_) => None,
        };

        if normal_routes.is_empty() && self_route.is_none() {
            let self_rejection = match self_result.clone() {
                SelfFeasibility::Rejected(reason) => reason,
                SelfFeasibility::Feasible { .. } => unreachable!("self route would exist"),
            };

            return Ok(PlanOutcome::NoFeasibleRoute(NoFeasibleRouteEvidence {
                execution: request.execution,
                stage: request.stage.id,
                origin: request.origin,
                node_rejections: rejected,
                self_rejection,
            }));
        }

        Ok(PlanOutcome::Planned(PlanDecision {
            routes: RouteSet::new(normal_routes, self_route),
            feasible,
            rejected,
            self_result,
        }))
    }
}

fn validate_policy(policy: &PlanPolicy) -> Result<(), PlannerError> {
    if !policy.risk_weight.is_finite() || policy.risk_weight < 0.0 {
        return Err(PlannerError::InvalidPolicy);
    }
    Ok(())
}

fn validate_node(node: &NodeProfile) -> Result<(), PlannerError> {
    if !node.compute_capacity.is_finite()
        || node.compute_capacity <= 0.0
        || !node.failure_score.is_finite()
        || node.failure_score < 0.0
        || node.available_memory > node.memory_capacity
    {
        return Err(PlannerError::InvalidNodeProfile(node.id));
    }
    Ok(())
}

fn evaluate_node(
    request: &PlanRequest<'_>,
    node: &NodeProfile,
) -> Result<Result<FeasibleCandidate, NodeRejection>, PlannerError> {
    validate_node(node)?;

    let rejection = |reason| NodeRejection { node: node.id, reason };

    match node.state {
        NodeState::Dead => return Ok(Err(rejection(RejectionReason::NodeDead))),
        NodeState::Draining => return Ok(Err(rejection(RejectionReason::NodeDraining))),
        NodeState::Alive => {}
    }

    if node.available_memory < request.stage.memory {
        return Ok(Err(rejection(RejectionReason::InsufficientMemory {
            required: request.stage.memory,
            available: node.available_memory,
        })));
    }

    let transfer_cost = if node.id == request.origin {
        Cost::ZERO
    } else {
        let link = match request.cluster.link(request.origin, node.id) {
            Some(link) => link,
            None => return Ok(Err(rejection(RejectionReason::NoRouteFromOrigin))),
        };

        if !link.bandwidth_bytes_per_cost_unit.is_finite()
            || link.bandwidth_bytes_per_cost_unit <= 0.0
        {
            return Err(PlannerError::InvalidLinkProfile {
                from: link.from,
                to: link.to,
            });
        }

        let serialization = request.stage.input_bytes as f64 / link.bandwidth_bytes_per_cost_unit;
        checked_cost(link.latency.0 + serialization)?
    };

    let compute_cost = checked_cost(request.stage.work as f64 / node.compute_capacity)?;
    let risk_cost = checked_cost(compute_cost.0 * node.failure_score * request.policy.risk_weight)?;
    let total_cost = checked_cost(compute_cost.0 + transfer_cost.0 + risk_cost.0)?;

    Ok(Ok(FeasibleCandidate {
        node: node.id,
        compute_cost,
        transfer_cost,
        risk_cost,
        total_cost,
    }))
}

fn evaluate_self(
    request: &PlanRequest<'_>,
    origin: &NodeProfile,
) -> Result<SelfFeasibility, PlannerError> {
    if !request.policy.self_enabled {
        return Ok(SelfFeasibility::Rejected(SelfRejection::DisabledByPolicy));
    }

    validate_node(origin)?;
    if origin.state != NodeState::Alive {
        return Ok(SelfFeasibility::Rejected(SelfRejection::OriginUnavailable));
    }

    if origin.available_memory < request.stage.memory {
        return Ok(SelfFeasibility::Rejected(SelfRejection::InsufficientMemory {
            required: request.stage.memory,
            available: origin.available_memory,
        }));
    }

    let compute = checked_cost(request.stage.work as f64 / origin.compute_capacity)?;
    let risk = checked_cost(compute.0 * origin.failure_score * request.policy.risk_weight)?;
    Ok(SelfFeasibility::Feasible {
        cost: checked_cost(compute.0 + risk.0)?,
    })
}

fn checked_cost(value: f64) -> Result<Cost, PlannerError> {
    Cost::new(value).ok_or(PlannerError::InvalidCost)
}

pub fn stable_route_id(
    execution: ExecutionId,
    stage: StageId,
    epoch: Epoch,
    target: RouteTarget,
) -> RouteId {
    let target_bits = match target {
        RouteTarget::Node(node) => node.0,
        RouteTarget::Self_ => u128::MAX,
    };

    let mut x = execution.0
        ^ target_bits.rotate_left(29)
        ^ ((stage.0 as u128) << 64)
        ^ epoch.0 as u128;
    x ^= x >> 33;
    x = x.wrapping_mul(0xff51afd7ed558ccdff51afd7ed558ccd_u128);
    x ^= x >> 29;
    x = x.wrapping_mul(0xc4ceb9fe1a85ec53c4ceb9fe1a85ec53_u128);
    x ^= x >> 32;
    RouteId(x)
}

#[cfg(test)]
mod tests {
    use super::*;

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
            latency: Cost::new(latency).unwrap(),
            bandwidth_bytes_per_cost_unit: 1000.0,
            available: true,
        }
    }

    fn stage() -> StageProfile {
        StageProfile {
            id: StageId(0),
            work: 1000,
            memory: 10,
            input_bytes: 100,
        }
    }

    #[test]
    fn lower_completion_cost_wins() {
        let cluster = ClusterSnapshot {
            nodes: vec![node(1, 20.0), node(2, 100.0), node(3, 50.0)],
            links: vec![link(1, 2, 1.0), link(1, 3, 1.0)],
        };
        let planner = GreedyPlanner;
        let outcome = planner
            .plan(PlanRequest {
                execution: ExecutionId(7),
                epoch: Epoch(0),
                stage: &stage(),
                origin: NodeId(1),
                cluster: &cluster,
                policy: &PlanPolicy::default(),
            })
            .unwrap();

        let decision = match outcome {
            PlanOutcome::Planned(decision) => decision,
            _ => panic!("expected plan"),
        };
        assert_eq!(decision.routes.candidates()[0].target, RouteTarget::Node(NodeId(2)));
    }

    #[test]
    fn transfer_cost_can_make_slower_local_node_win() {
        let cluster = ClusterSnapshot {
            nodes: vec![node(1, 50.0), node(2, 100.0)],
            links: vec![LinkProfile {
                from: NodeId(1),
                to: NodeId(2),
                latency: Cost(100.0),
                bandwidth_bytes_per_cost_unit: 10.0,
                available: true,
            }],
        };
        let planner = GreedyPlanner;
        let outcome = planner
            .plan(PlanRequest {
                execution: ExecutionId(8),
                epoch: Epoch(0),
                stage: &stage(),
                origin: NodeId(1),
                cluster: &cluster,
                policy: &PlanPolicy::default(),
            })
            .unwrap();
        let decision = match outcome {
            PlanOutcome::Planned(decision) => decision,
            _ => panic!("expected plan"),
        };
        assert_eq!(decision.routes.candidates()[0].target, RouteTarget::Node(NodeId(1)));
    }

    #[test]
    fn self_is_last_and_can_coexist_with_local_node() {
        let cluster = ClusterSnapshot {
            nodes: vec![node(1, 100.0), node(2, 50.0)],
            links: vec![link(1, 2, 1.0)],
        };
        let planner = GreedyPlanner;
        let outcome = planner
            .plan(PlanRequest {
                execution: ExecutionId(9),
                epoch: Epoch(0),
                stage: &stage(),
                origin: NodeId(1),
                cluster: &cluster,
                policy: &PlanPolicy::default(),
            })
            .unwrap();
        let decision = match outcome {
            PlanOutcome::Planned(decision) => decision,
            _ => panic!("expected plan"),
        };
        assert!(decision.routes.candidates().iter().any(|route| route.target == RouteTarget::Node(NodeId(1))));
        assert_eq!(decision.routes.candidates().last().unwrap().target, RouteTarget::Self_);
    }

    #[test]
    fn no_feasible_route_requires_self_rejection() {
        let mut origin = node(1, 20.0);
        origin.available_memory = 5;
        let cluster = ClusterSnapshot {
            nodes: vec![origin],
            links: Vec::new(),
        };
        let planner = GreedyPlanner;
        let outcome = planner
            .plan(PlanRequest {
                execution: ExecutionId(10),
                epoch: Epoch(0),
                stage: &stage(),
                origin: NodeId(1),
                cluster: &cluster,
                policy: &PlanPolicy::default(),
            })
            .unwrap();
        let evidence = match outcome {
            PlanOutcome::NoFeasibleRoute(evidence) => evidence,
            _ => panic!("expected no feasible route"),
        };
        assert!(matches!(evidence.self_rejection, SelfRejection::InsufficientMemory { .. }));
    }

    #[test]
    fn same_input_produces_same_plan() {
        let cluster = ClusterSnapshot {
            nodes: vec![node(1, 20.0), node(2, 100.0), node(3, 50.0)],
            links: vec![link(1, 2, 1.0), link(1, 3, 2.0)],
        };
        let planner = GreedyPlanner;
        let policy = PlanPolicy::default();
        let stage = stage();
        let first = planner
            .plan(PlanRequest {
                execution: ExecutionId(11),
                epoch: Epoch(3),
                stage: &stage,
                origin: NodeId(1),
                cluster: &cluster,
                policy: &policy,
            })
            .unwrap();
        let second = planner
            .plan(PlanRequest {
                execution: ExecutionId(11),
                epoch: Epoch(3),
                stage: &stage,
                origin: NodeId(1),
                cluster: &cluster,
                policy: &policy,
            })
            .unwrap();
        assert_eq!(first, second);
    }
}
