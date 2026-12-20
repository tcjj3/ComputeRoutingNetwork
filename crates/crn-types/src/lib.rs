#![no_std]

use core::ops::Add;

macro_rules! id_type {
    ($name:ident, $inner:ty) => {
        #[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, PartialOrd, Ord)]
        pub struct $name(pub $inner);
    };
}

id_type!(NodeId, u128);
id_type!(ExecutionId, u128);
id_type!(RouteId, u128);
id_type!(LeaseId, u128);
id_type!(ReservationId, u128);
id_type!(StageId, u32);
id_type!(Epoch, u64);
id_type!(SimTime, u64);


#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct ReservationRef {
    pub id: ReservationId,
    pub node: NodeId,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum RouteTarget {
    Node(NodeId),
    Self_,
}

impl RouteTarget {
    pub fn is_terminal(self) -> bool {
        matches!(self, Self::Self_)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, PartialOrd)]
pub struct Cost(pub f64);

impl Cost {
    pub const ZERO: Self = Self(0.0);

    pub fn new(value: f64) -> Option<Self> {
        if value.is_finite() && value >= 0.0 {
            Some(Self(value))
        } else {
            None
        }
    }
}

impl Add for Cost {
    type Output = Self;

    fn add(self, rhs: Self) -> Self::Output {
        Self(self.0 + rhs.0)
    }
}
