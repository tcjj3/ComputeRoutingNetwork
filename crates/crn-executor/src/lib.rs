#![no_std]

//! Platform-neutral stage execution contract.
//!
//! The reducer decides *when* a stage may run. An executor decides *how* a
//! stage body is carried out on a concrete backend. Keeping this boundary in a
//! no_std crate lets the same Execution semantics drive hosted CPU/GPU workers
//! and the freestanding CRN ELF.

use crn_types::{Epoch, ExecutionId, RouteId, StageId};

#[repr(u32)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ExecutorKind {
    Cpu = 1,
    Gpu = 2,
}

impl ExecutorKind {
    pub const fn code(self) -> u32 {
        self as u32
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StageWork {
    /// A deterministic, embarrassingly parallel range used while the generic
    /// executor boundary is being proven. CPU and future GPU backends can both
    /// implement the same logical work without changing reducer semantics.
    SyntheticRange { items: u64 },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct StageRequest {
    pub execution_id: ExecutionId,
    pub stage: StageId,
    pub route: RouteId,
    pub epoch: Epoch,
    pub work: StageWork,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ExecutorTelemetry {
    /// Backend-defined concurrency actually used for this dispatch.
    pub concurrency: u32,
    /// Number of backend dispatch units (CPU chunks, GPU launches, etc.).
    pub dispatch_units: u32,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct StageOutput {
    pub executor: ExecutorKind,
    pub value: u64,
    pub telemetry: ExecutorTelemetry,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ExecutorError {
    Unsupported,
    Unavailable,
    Busy,
    Failed(u32),
}

/// Prefer `primary` for a stage, but fall back when that backend either does
/// not implement the logical work or is not presently available. Backend
/// failures and busy conditions remain visible to the caller; this helper is
/// deliberately not a retry loop.
pub fn execute_preferred<P, F>(
    primary: &mut P,
    fallback: &mut F,
    request: StageRequest,
) -> Result<StageOutput, ExecutorError>
where
    P: StageExecutor,
    F: StageExecutor,
{
    if primary.supports(request.work) {
        match primary.execute(request) {
            Ok(output) => return Ok(output),
            Err(ExecutorError::Unsupported) | Err(ExecutorError::Unavailable) => {}
            Err(error) => return Err(error),
        }
    }
    fallback.execute(request)
}

pub trait StageExecutor {
    fn kind(&self) -> ExecutorKind;

    fn supports(&self, work: StageWork) -> bool;

    fn execute(&mut self, request: StageRequest) -> Result<StageOutput, ExecutorError>;
}

#[cfg(test)]
mod tests {
    use super::*;
    use crn_types::{Epoch, ExecutionId, RouteId, StageId};

    struct FakeCpu;

    impl StageExecutor for FakeCpu {
        fn kind(&self) -> ExecutorKind { ExecutorKind::Cpu }

        fn supports(&self, work: StageWork) -> bool {
            matches!(work, StageWork::SyntheticRange { .. })
        }

        fn execute(&mut self, request: StageRequest) -> Result<StageOutput, ExecutorError> {
            if !self.supports(request.work) { return Err(ExecutorError::Unsupported); }
            let items = match request.work {
                StageWork::SyntheticRange { items } => items,
            };
            Ok(StageOutput {
                executor: self.kind(),
                value: items,
                telemetry: ExecutorTelemetry { concurrency: 1, dispatch_units: 1 },
            })
        }
    }

    #[test]
    fn executor_contract_is_platform_neutral() {
        let mut exec = FakeCpu;
        let out = exec.execute(StageRequest {
            execution_id: ExecutionId(1),
            stage: StageId(2),
            route: RouteId(3),
            epoch: Epoch(4),
            work: StageWork::SyntheticRange { items: 17 },
        }).unwrap();
        assert_eq!(out.executor, ExecutorKind::Cpu);
        assert_eq!(out.value, 17);
        assert_eq!(out.telemetry.concurrency, 1);
    }

    #[test]
    fn executor_kind_codes_are_stable() {
        assert_eq!(ExecutorKind::Cpu.code(), 1);
        assert_eq!(ExecutorKind::Gpu.code(), 2);
    }

    struct UnavailableGpu;

    impl StageExecutor for UnavailableGpu {
        fn kind(&self) -> ExecutorKind { ExecutorKind::Gpu }

        fn supports(&self, _work: StageWork) -> bool { true }

        fn execute(&mut self, _request: StageRequest) -> Result<StageOutput, ExecutorError> {
            Err(ExecutorError::Unavailable)
        }
    }

    struct FailedGpu;

    impl StageExecutor for FailedGpu {
        fn kind(&self) -> ExecutorKind { ExecutorKind::Gpu }

        fn supports(&self, _work: StageWork) -> bool { true }

        fn execute(&mut self, _request: StageRequest) -> Result<StageOutput, ExecutorError> {
            Err(ExecutorError::Failed(7))
        }
    }

    fn request() -> StageRequest {
        StageRequest {
            execution_id: ExecutionId(1),
            stage: StageId(0),
            route: RouteId(2),
            epoch: Epoch(3),
            work: StageWork::SyntheticRange { items: 9 },
        }
    }

    #[test]
    fn unavailable_primary_falls_back() {
        let mut gpu = UnavailableGpu;
        let mut cpu = FakeCpu;
        let out = execute_preferred(&mut gpu, &mut cpu, request()).unwrap();
        assert_eq!(out.executor, ExecutorKind::Cpu);
        assert_eq!(out.value, 9);
    }

    #[test]
    fn failed_primary_is_not_hidden_by_fallback() {
        let mut gpu = FailedGpu;
        let mut cpu = FakeCpu;
        assert_eq!(
            execute_preferred(&mut gpu, &mut cpu, request()),
            Err(ExecutorError::Failed(7)),
        );
    }
}
