use alloc::vec::Vec;
#[cfg(test)]
use alloc::vec;
use crn_types::{Cost, RouteId, RouteTarget};

#[derive(Clone, Debug, PartialEq)]
pub struct RouteCandidate {
    pub id: RouteId,
    pub target: RouteTarget,
    pub cost: Cost,
}

#[derive(Clone, Debug, PartialEq)]
pub struct RouteSet {
    candidates: Vec<RouteCandidate>,
    cursor: usize,
}

#[derive(Clone, Debug, PartialEq)]
pub enum NextRoute {
    Candidate(RouteCandidate),
    Exhausted,
}

impl RouteSet {
    pub fn new(mut normal: Vec<RouteCandidate>, self_route: Option<RouteCandidate>) -> Self {
        normal.sort_by(|a, b| {
            a.cost
                .partial_cmp(&b.cost)
                .expect("route cost must not be NaN")
                .then_with(|| a.id.cmp(&b.id))
        });

        if let Some(route) = self_route {
            assert_eq!(route.target, RouteTarget::Self_);
            normal.push(route);
        }

        Self {
            candidates: normal,
            cursor: 0,
        }
    }

    pub fn next(&mut self) -> NextRoute {
        match self.candidates.get(self.cursor).cloned() {
            Some(route) => {
                self.cursor += 1;
                NextRoute::Candidate(route)
            }
            None => NextRoute::Exhausted,
        }
    }

    pub fn len(&self) -> usize {
        self.candidates.len()
    }

    pub fn is_empty(&self) -> bool {
        self.candidates.is_empty()
    }

    pub fn candidates(&self) -> &[RouteCandidate] {
        &self.candidates
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crn_types::{NodeId, RouteTarget};

    #[test]
    fn self_is_always_last() {
        let routes = RouteSet::new(
            vec![
                RouteCandidate { id: RouteId(2), target: RouteTarget::Node(NodeId(2)), cost: Cost(1.0) },
                RouteCandidate { id: RouteId(1), target: RouteTarget::Node(NodeId(1)), cost: Cost(2.0) },
            ],
            Some(RouteCandidate { id: RouteId(99), target: RouteTarget::Self_, cost: Cost(0.0) }),
        );

        assert_eq!(routes.candidates().last().unwrap().target, RouteTarget::Self_);
    }
}
