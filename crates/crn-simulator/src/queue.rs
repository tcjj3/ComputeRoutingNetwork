use std::{cmp::Ordering, collections::BinaryHeap};
use crn_types::SimTime;
use crate::{ScheduledEvent, SimEvent};

impl Ord for ScheduledEvent {
    fn cmp(&self, other: &Self) -> Ordering {
        other
            .at
            .cmp(&self.at)
            .then_with(|| other.sequence.cmp(&self.sequence))
    }
}

impl PartialOrd for ScheduledEvent {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

#[derive(Default)]
pub struct EventQueue {
    heap: BinaryHeap<ScheduledEvent>,
    next_sequence: u64,
}

impl EventQueue {
    pub fn schedule(&mut self, at: SimTime, kind: SimEvent) {
        let sequence = self.next_sequence;
        self.next_sequence = self.next_sequence.checked_add(1).expect("event sequence overflow");
        self.heap.push(ScheduledEvent { at, sequence, kind });
    }

    pub fn pop(&mut self) -> Option<ScheduledEvent> {
        self.heap.pop()
    }

    pub fn is_empty(&self) -> bool {
        self.heap.is_empty()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crn_core::ExecutionEvent;
    use crn_types::ExecutionId;

    #[test]
    fn earliest_event_wins_and_ties_use_sequence() {
        let mut q = EventQueue::default();
        q.schedule(SimTime(10), SimEvent::Execution { execution: ExecutionId(1), event: ExecutionEvent::Start });
        q.schedule(SimTime(5), SimEvent::Execution { execution: ExecutionId(2), event: ExecutionEvent::Start });
        q.schedule(SimTime(5), SimEvent::Execution { execution: ExecutionId(3), event: ExecutionEvent::Start });

        let a = q.pop().unwrap();
        let b = q.pop().unwrap();
        let c = q.pop().unwrap();

        assert_eq!(a.at, SimTime(5));
        assert_eq!(a.sequence, 1);
        assert_eq!(b.at, SimTime(5));
        assert_eq!(b.sequence, 2);
        assert_eq!(c.at, SimTime(10));
    }
}
