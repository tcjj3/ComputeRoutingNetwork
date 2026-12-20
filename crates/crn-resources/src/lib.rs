#![no_std]

extern crate alloc;

use alloc::{collections::BTreeMap, vec::Vec};

use crn_types::{Epoch, ExecutionId, NodeId, ReservationId, ReservationRef, RouteId, StageId};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct ResourceCapacity {
    pub compute_units: u64,
    pub memory_units: u64,
    pub execution_slots: u32,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct ResourceUsage {
    pub compute_units: u64,
    pub memory_units: u64,
    pub execution_slots: u32,
}

impl ResourceUsage {
    fn checked_add(self, rhs: ResourceRequest) -> Option<Self> {
        Some(Self {
            compute_units: self.compute_units.checked_add(rhs.compute_units)?,
            memory_units: self.memory_units.checked_add(rhs.memory_units)?,
            execution_slots: self.execution_slots.checked_add(rhs.execution_slots)?,
        })
    }

    fn checked_sub(self, rhs: ResourceRequest) -> Option<Self> {
        Some(Self {
            compute_units: self.compute_units.checked_sub(rhs.compute_units)?,
            memory_units: self.memory_units.checked_sub(rhs.memory_units)?,
            execution_slots: self.execution_slots.checked_sub(rhs.execution_slots)?,
        })
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct ResourceRequest {
    pub compute_units: u64,
    pub memory_units: u64,
    pub execution_slots: u32,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ReservationRejection {
    InsufficientCompute { required: u64, available: u64 },
    InsufficientMemory { required: u64, available: u64 },
    NoExecutionSlot { required: u32, available: u32 },
    ResourceOverflow,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ReservationState {
    Reserved,
    Active,
    Released,
    Revoked,
}

impl ReservationState {
    pub fn is_terminal(self) -> bool {
        matches!(self, Self::Released | Self::Revoked)
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Reservation {
    pub id: ReservationId,
    pub node: NodeId,
    pub execution: ExecutionId,
    pub stage: StageId,
    pub route: RouteId,
    pub epoch: Epoch,
    pub resources: ResourceRequest,
    pub state: ReservationState,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ResourceError {
    UnknownReservation(ReservationId),
    WrongNode { expected: NodeId, actual: NodeId },
    IllegalState { reservation: ReservationId, state: ReservationState },
    AccountingUnderflow,
    AccountingOverflow,
    CapacityExceeded,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ResourcePool {
    pub capacity: ResourceCapacity,
    pub reserved: ResourceUsage,
    pub active: ResourceUsage,
}

impl ResourcePool {
    pub fn new(capacity: ResourceCapacity) -> Self {
        Self {
            capacity,
            reserved: ResourceUsage::default(),
            active: ResourceUsage::default(),
        }
    }

    pub fn available(&self) -> ResourceCapacity {
        let used_compute = self.reserved.compute_units + self.active.compute_units;
        let used_memory = self.reserved.memory_units + self.active.memory_units;
        let used_slots = self.reserved.execution_slots + self.active.execution_slots;

        ResourceCapacity {
            compute_units: self.capacity.compute_units.saturating_sub(used_compute),
            memory_units: self.capacity.memory_units.saturating_sub(used_memory),
            execution_slots: self.capacity.execution_slots.saturating_sub(used_slots),
        }
    }

    pub fn validate(&self) -> Result<(), ResourceError> {
        let compute = self
            .reserved
            .compute_units
            .checked_add(self.active.compute_units)
            .ok_or(ResourceError::AccountingOverflow)?;
        let memory = self
            .reserved
            .memory_units
            .checked_add(self.active.memory_units)
            .ok_or(ResourceError::AccountingOverflow)?;
        let slots = self
            .reserved
            .execution_slots
            .checked_add(self.active.execution_slots)
            .ok_or(ResourceError::AccountingOverflow)?;

        if compute > self.capacity.compute_units
            || memory > self.capacity.memory_units
            || slots > self.capacity.execution_slots
        {
            return Err(ResourceError::CapacityExceeded);
        }

        Ok(())
    }
}

pub struct ResourceManager {
    pub node: NodeId,
    pub pool: ResourcePool,
    reservations: BTreeMap<ReservationId, Reservation>,
}

impl ResourceManager {
    pub fn new(node: NodeId, capacity: ResourceCapacity) -> Self {
        Self {
            node,
            pool: ResourcePool::new(capacity),
            reservations: BTreeMap::new(),
        }
    }

    pub fn reservation(&self, id: ReservationId) -> Option<&Reservation> {
        self.reservations.get(&id)
    }

    pub fn reservations(&self) -> impl Iterator<Item = &Reservation> {
        self.reservations.values()
    }

    pub fn try_reserve(
        &mut self,
        id: ReservationId,
        execution: ExecutionId,
        stage: StageId,
        route: RouteId,
        epoch: Epoch,
        request: ResourceRequest,
    ) -> Result<ReservationRef, ReservationRejection> {
        let available = self.pool.available();

        if request.compute_units > available.compute_units {
            return Err(ReservationRejection::InsufficientCompute {
                required: request.compute_units,
                available: available.compute_units,
            });
        }
        if request.memory_units > available.memory_units {
            return Err(ReservationRejection::InsufficientMemory {
                required: request.memory_units,
                available: available.memory_units,
            });
        }
        if request.execution_slots > available.execution_slots {
            return Err(ReservationRejection::NoExecutionSlot {
                required: request.execution_slots,
                available: available.execution_slots,
            });
        }

        self.pool.reserved = self
            .pool
            .reserved
            .checked_add(request)
            .ok_or(ReservationRejection::ResourceOverflow)?;

        let reservation = Reservation {
            id,
            node: self.node,
            execution,
            stage,
            route,
            epoch,
            resources: request,
            state: ReservationState::Reserved,
        };
        self.reservations.insert(id, reservation);
        self.pool
            .validate()
            .map_err(|_| ReservationRejection::ResourceOverflow)?;

        Ok(ReservationRef { id, node: self.node })
    }

    pub fn activate(&mut self, reference: ReservationRef) -> Result<(), ResourceError> {
        if reference.node != self.node {
            return Err(ResourceError::WrongNode {
                expected: self.node,
                actual: reference.node,
            });
        }

        let request = {
            let reservation = self
                .reservations
                .get(&reference.id)
                .ok_or(ResourceError::UnknownReservation(reference.id))?;
            if reservation.state != ReservationState::Reserved {
                return Err(ResourceError::IllegalState {
                    reservation: reference.id,
                    state: reservation.state,
                });
            }
            reservation.resources
        };

        self.pool.reserved = self
            .pool
            .reserved
            .checked_sub(request)
            .ok_or(ResourceError::AccountingUnderflow)?;
        self.pool.active = self
            .pool
            .active
            .checked_add(request)
            .ok_or(ResourceError::AccountingOverflow)?;

        self.reservations
            .get_mut(&reference.id)
            .expect("reservation existence checked above")
            .state = ReservationState::Active;
        self.pool.validate()?;
        Ok(())
    }

    pub fn release(&mut self, reference: ReservationRef) -> Result<(), ResourceError> {
        self.finish(reference, ReservationState::Released)
    }

    pub fn revoke(&mut self, reference: ReservationRef) -> Result<(), ResourceError> {
        self.finish(reference, ReservationState::Revoked)
    }

    pub fn revoke_all(&mut self) -> Result<(), ResourceError> {
        let ids: Vec<ReservationId> = self.reservations.keys().copied().collect();
        for id in ids {
            let reference = ReservationRef { id, node: self.node };
            let terminal = self
                .reservations
                .get(&id)
                .map(|reservation| reservation.state.is_terminal())
                .unwrap_or(true);
            if !terminal {
                self.revoke(reference)?;
            }
        }
        Ok(())
    }

    fn finish(
        &mut self,
        reference: ReservationRef,
        terminal_state: ReservationState,
    ) -> Result<(), ResourceError> {
        if reference.node != self.node {
            return Err(ResourceError::WrongNode {
                expected: self.node,
                actual: reference.node,
            });
        }

        let (state, request) = {
            let reservation = self
                .reservations
                .get(&reference.id)
                .ok_or(ResourceError::UnknownReservation(reference.id))?;
            (reservation.state, reservation.resources)
        };

        match state {
            ReservationState::Reserved => {
                self.pool.reserved = self
                    .pool
                    .reserved
                    .checked_sub(request)
                    .ok_or(ResourceError::AccountingUnderflow)?;
            }
            ReservationState::Active => {
                self.pool.active = self
                    .pool
                    .active
                    .checked_sub(request)
                    .ok_or(ResourceError::AccountingUnderflow)?;
            }
            ReservationState::Released | ReservationState::Revoked => {
                return Ok(());
            }
        }

        self.reservations
            .get_mut(&reference.id)
            .expect("reservation existence checked above")
            .state = terminal_state;
        self.pool.validate()?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn capacity() -> ResourceCapacity {
        ResourceCapacity {
            compute_units: 10,
            memory_units: 100,
            execution_slots: 1,
        }
    }

    fn request(memory: u64) -> ResourceRequest {
        ResourceRequest {
            compute_units: 1,
            memory_units: memory,
            execution_slots: 1,
        }
    }

    #[test]
    fn atomic_reservation_never_oversubscribes() {
        let mut manager = ResourceManager::new(NodeId(1), capacity());
        let first = manager
            .try_reserve(
                ReservationId(1),
                ExecutionId(1),
                StageId(0),
                RouteId(1),
                Epoch(0),
                request(70),
            )
            .unwrap();

        let second = manager.try_reserve(
            ReservationId(2),
            ExecutionId(2),
            StageId(0),
            RouteId(2),
            Epoch(0),
            request(70),
        );

        assert!(matches!(second, Err(ReservationRejection::InsufficientMemory { .. }) | Err(ReservationRejection::NoExecutionSlot { .. })));
        assert_eq!(manager.pool.reserved.memory_units, 70);
        assert_eq!(manager.pool.reserved.execution_slots, 1);
        manager.pool.validate().unwrap();
        manager.release(first).unwrap();
        assert_eq!(manager.pool.available(), capacity());
    }

    #[test]
    fn activate_moves_reserved_to_active_without_changing_total_usage() {
        let mut manager = ResourceManager::new(NodeId(1), capacity());
        let reference = manager
            .try_reserve(
                ReservationId(1),
                ExecutionId(1),
                StageId(0),
                RouteId(1),
                Epoch(0),
                request(40),
            )
            .unwrap();

        manager.activate(reference).unwrap();
        assert_eq!(manager.pool.reserved.memory_units, 0);
        assert_eq!(manager.pool.active.memory_units, 40);
        assert_eq!(manager.pool.active.execution_slots, 1);
        manager.pool.validate().unwrap();
    }

    #[test]
    fn terminal_reservation_cannot_consume_resources_twice() {
        let mut manager = ResourceManager::new(NodeId(1), capacity());
        let reference = manager
            .try_reserve(
                ReservationId(1),
                ExecutionId(1),
                StageId(0),
                RouteId(1),
                Epoch(0),
                request(20),
            )
            .unwrap();

        manager.activate(reference).unwrap();
        manager.release(reference).unwrap();
        manager.release(reference).unwrap();
        assert_eq!(manager.pool.available(), capacity());
        assert_eq!(
            manager.reservation(reference.id).unwrap().state,
            ReservationState::Released
        );
    }
}
