use crn_types::SimTime;

#[derive(Debug, Default)]
pub struct SimClock {
    now: SimTime,
}

impl SimClock {
    pub fn now(&self) -> SimTime {
        self.now
    }

    pub fn advance_to(&mut self, time: SimTime) {
        assert!(time >= self.now, "simulation time cannot go backwards");
        self.now = time;
    }
}
