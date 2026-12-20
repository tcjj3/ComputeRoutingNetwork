#![no_std]
#![cfg_attr(feature = "baremetal-oom-handler", feature(alloc_error_handler))]

//! Freestanding C-ABI bridge between the assembly bare-metal substrate and
//! the platform-neutral CRN runtime/core crates.
//!
//! Alpha.3.13 keeps that boundary and adds a GPU-first executor chain: a real `Execution`
//! now runs through the same reducer / epoch / reservation semantics used by
//! the simulator, while the actual stage body is executed directly on the
//! bare-metal CPU.

extern crate alloc;

use alloc::vec;
#[cfg(not(test))]
use core::{
    alloc::{GlobalAlloc, Layout},
    panic::PanicInfo,
    ptr,
    sync::atomic::{AtomicUsize, Ordering},
};

use crn_core::{
    apply_event, Action, Execution, ExecutionEvent, ExecutionState, Lease, LeaseState,
    RouteCandidate, RouteSet,
};
use crn_resources::{ResourceCapacity, ResourceManager, ResourceRequest};
use crn_executor::{
    execute_preferred, ExecutorError, ExecutorKind, ExecutorTelemetry, StageExecutor, StageOutput,
    StageRequest, StageWork,
};
use crn_runtime_core::{RuntimeCore, RuntimePhase};
use crn_types::{
    Cost, Epoch, ExecutionId, LeaseId, NodeId, ReservationId, RouteId, RouteTarget, SimTime,
    StageId,
};

/* ------------------------------------------------------------------------- */
/* Bootstrap allocator                                                        */
/* ------------------------------------------------------------------------- */

/*
 * The reducer/resource code uses alloc::Vec/BTreeMap. Hosted builds get their
 * allocator from the OS; the freestanding ELF must provide one itself.
 *
 * Alpha.3.10 uses a deliberately tiny monotonic arena. It is NOT the final CRN
 * memory manager: there is no reclaim, and it exists only to prove that the
 * real CRN logical core can execute after ExitBootServices. A later milestone
 * will replace this with allocator pages derived from the UEFI memory map.
 */
const BOOT_HEAP_SIZE: usize = 256 * 1024;

#[repr(align(64))]
struct BootHeap([u8; BOOT_HEAP_SIZE]);

#[cfg(not(test))]
static mut BOOT_HEAP: BootHeap = BootHeap([0; BOOT_HEAP_SIZE]);
#[cfg(not(test))]
static BOOT_HEAP_NEXT: AtomicUsize = AtomicUsize::new(0);

#[cfg(not(test))]
struct BootstrapAllocator;

#[cfg(not(test))]
unsafe impl GlobalAlloc for BootstrapAllocator {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let base = ptr::addr_of_mut!(BOOT_HEAP.0) as *mut u8 as usize;
        let align_mask = layout.align().wrapping_sub(1);

        loop {
            let old = BOOT_HEAP_NEXT.load(Ordering::Relaxed);
            let absolute = match base.checked_add(old) {
                Some(value) => value,
                None => return ptr::null_mut(),
            };
            let aligned_absolute = match absolute.checked_add(align_mask) {
                Some(value) => value & !align_mask,
                None => return ptr::null_mut(),
            };
            let aligned = aligned_absolute - base;
            let new = match aligned.checked_add(layout.size()) {
                Some(value) => value,
                None => return ptr::null_mut(),
            };
            if new > BOOT_HEAP_SIZE {
                return ptr::null_mut();
            }

            if BOOT_HEAP_NEXT
                .compare_exchange_weak(old, new, Ordering::Relaxed, Ordering::Relaxed)
                .is_ok()
            {
                return (base + aligned) as *mut u8;
            }
        }
    }

    unsafe fn dealloc(&self, _ptr: *mut u8, _layout: Layout) {
        /* Monotonic bootstrap arena: reclaimed only by reboot. */
    }
}

#[cfg(not(test))]
#[global_allocator]
static GLOBAL_ALLOCATOR: BootstrapAllocator = BootstrapAllocator;

#[cfg(all(not(test), feature = "baremetal-oom-handler"))]
extern "C" {
    fn crn_bm_fatal_halt() -> !;
}

#[cfg(all(not(test), feature = "baremetal-oom-handler"))]
#[alloc_error_handler]
fn alloc_error(_layout: Layout) -> ! {
    unsafe { crn_bm_fatal_halt() }
}

/* ------------------------------------------------------------------------- */
/* Runtime phase bridge                                                       */
/* ------------------------------------------------------------------------- */

static mut RUNTIME: RuntimeCore = RuntimeCore::new(NodeId(0));

#[cfg(not(test))]
#[panic_handler]
fn panic(_info: &PanicInfo<'_>) -> ! {
    #[cfg(feature = "baremetal-oom-handler")]
    unsafe {
        crn_bm_fatal_halt()
    }

    #[cfg(not(feature = "baremetal-oom-handler"))]
    loop {
        core::hint::spin_loop();
    }
}

#[inline(always)]
fn phase_code(phase: RuntimePhase) -> u32 {
    match phase {
        RuntimePhase::Bootstrap => 0,
        RuntimePhase::SelfReady => 1,
        RuntimePhase::ControlReady => 2,
        RuntimePhase::Routable => 3,
        RuntimePhase::Draining => 4,
    }
}

#[no_mangle]
pub extern "C" fn crn_bm_runtime_init() -> u32 {
    unsafe {
        RUNTIME = RuntimeCore::new(NodeId(0));
        phase_code(RUNTIME.phase())
    }
}

#[no_mangle]
pub extern "C" fn crn_bm_runtime_mark_self_ready() -> u32 {
    unsafe {
        RUNTIME.mark_self_ready();
        phase_code(RUNTIME.phase())
    }
}

#[no_mangle]
pub extern "C" fn crn_bm_runtime_mark_control_ready() -> u32 {
    unsafe {
        RUNTIME.mark_control_ready();
        phase_code(RUNTIME.phase())
    }
}

#[no_mangle]
pub extern "C" fn crn_bm_runtime_bind_node_id(node_lo: u64) -> u32 {
    unsafe {
        RUNTIME.bind_local_node(NodeId(node_lo as u128));
        phase_code(RUNTIME.phase())
    }
}

#[no_mangle]
pub extern "C" fn crn_bm_runtime_mark_routable() -> u32 {
    unsafe {
        RUNTIME.mark_routable();
        phase_code(RUNTIME.phase())
    }
}

#[no_mangle]
pub extern "C" fn crn_bm_runtime_phase() -> u32 {
    unsafe { phase_code(RUNTIME.phase()) }
}

#[no_mangle]
pub extern "C" fn crn_bm_runtime_node_lo() -> u64 {
    unsafe { RUNTIME.identity().local_node.0 as u64 }
}

/* ------------------------------------------------------------------------- */
/* Reducer-backed local execution smoke                                       */
/* ------------------------------------------------------------------------- */

const EXECUTION_ID: ExecutionId = ExecutionId(0x4352_4E45_5845_4301); /* CRNEXEC1 */
const REMOTE_ROUTE_ID: RouteId = RouteId(0x5245_4D54); /* REMT */
const SELF_ROUTE_ID: RouteId = RouteId(0x5345_4C46); /* SELF */
const RESERVATION_ID: ReservationId = ReservationId(0x5245_5356); /* RESV */
const LEASE_ID: LeaseId = LeaseId(0x4C45_4153); /* LEAS */
const WORK_ITEMS: u64 = 4096;
const WORK_CHUNK: u64 = 64;
const EXPECTED_RESULT: u64 = 0x7B09_9F04_A364_78DD;

#[derive(Clone, Copy)]
struct ExecutionSmokeStatus {
    status: u32,
    state: u32,
    epoch: u64,
    result: u64,
    reserved_slots: u32,
    active_slots: u32,
    committed_stage: u32,
    workers_used: u32,
    chunks: u32,
    executor: u32,
}

impl ExecutionSmokeStatus {
    const fn new() -> Self {
        Self {
            status: 0xFFFF_FFFF,
            state: 0,
            epoch: 0,
            result: 0,
            reserved_slots: 0,
            active_slots: 0,
            committed_stage: u32::MAX,
            workers_used: 0,
            chunks: 0,
            executor: 0,
        }
    }
}

static mut EXEC_SMOKE: ExecutionSmokeStatus = ExecutionSmokeStatus::new();

#[inline(always)]
fn execution_state_code(state: ExecutionState) -> u32 {
    match state {
        ExecutionState::Created => 0,
        ExecutionState::Planning => 1,
        ExecutionState::Ready => 2,
        ExecutionState::Reserving => 3,
        ExecutionState::Running => 4,
        ExecutionState::Committing => 5,
        ExecutionState::Rerouting => 6,
        ExecutionState::Waiting => 7,
        ExecutionState::Recovering => 8,
        ExecutionState::Completed => 9,
        ExecutionState::Failed => 10,
    }
}

#[inline(always)]
fn cpu_contribution(index: u64) -> u64 {
    /* SplitMix64-style independent work item. Each item can execute on any CPU;
     * the final wrapping sum is independent of chunk scheduling/order. */
    let mut x = 0x4352_4E5F_4350_5532u64
        .wrapping_add(index.wrapping_mul(0x9E37_79B9_7F4A_7C15));
    x ^= x >> 30;
    x = x.wrapping_mul(0xBF58_476D_1CE4_E5B9);
    x ^= x >> 27;
    x = x.wrapping_mul(0x94D0_49BB_1331_11EB);
    x ^ (x >> 31)
}

#[no_mangle]
pub extern "C" fn crn_bm_cpu_work_range(start: u64, end: u64) -> u64 {
    let mut acc = 0u64;
    let mut i = start;
    while i < end {
        acc = acc.wrapping_add(cpu_contribution(i));
        i += 1;
    }
    acc
}

#[cfg(not(test))]
extern "C" {
    fn crn_bm_cpu_pool_work(total_items: u64) -> u64;
    fn crn_bm_cpu_pool_workers_used() -> u32;
    fn crn_bm_cpu_pool_chunks() -> u32;
    fn crn_bm_ga10x_probe() -> u32;
    fn crn_bm_ga10x_device_id_raw() -> u32;
}

#[inline(always)]
fn ga10x_probe_state() -> u32 {
    #[cfg(not(test))]
    unsafe {
        return crn_bm_ga10x_probe();
    }

    #[cfg(test)]
    {
        0
    }
}

struct BareMetalCpuExecutor;
struct BareMetalGa10xExecutor;

#[inline(always)]
fn execute_cpu_pool(items: u64) -> (u64, u32, u32) {
    #[cfg(not(test))]
    unsafe {
        let result = crn_bm_cpu_pool_work(items);
        return (
            result,
            crn_bm_cpu_pool_workers_used(),
            crn_bm_cpu_pool_chunks(),
        );
    }

    #[cfg(test)]
    {
        (
            crn_bm_cpu_work_range(0, items),
            1,
            ((items + WORK_CHUNK - 1) / WORK_CHUNK) as u32,
        )
    }
}

impl StageExecutor for BareMetalCpuExecutor {
    fn kind(&self) -> ExecutorKind {
        ExecutorKind::Cpu
    }

    fn supports(&self, work: StageWork) -> bool {
        matches!(work, StageWork::SyntheticRange { .. })
    }

    fn execute(&mut self, request: StageRequest) -> Result<StageOutput, ExecutorError> {
        if !self.supports(request.work) {
            return Err(ExecutorError::Unsupported);
        }
        let items = match request.work {
            StageWork::SyntheticRange { items } => items,
        };
        let (value, workers, chunks) = execute_cpu_pool(items);
        Ok(StageOutput {
            executor: self.kind(),
            value,
            telemetry: ExecutorTelemetry {
                concurrency: workers,
                dispatch_units: chunks,
            },
        })
    }
}

/* Alpha.3.13 introduces the second concrete executor without pretending that
 * a QEMU machine has a GA10x GPU. Probe states are supplied by the assembly
 * hardware substrate:
 *   0 = no NVIDIA display function
 *   1 = NVIDIA present but not in the pinned upstream GA10x table
 *   2 = exact pinned-upstream GA10x desktop/workstation candidate
 *   3 = explicit test-only GPU mock, safe to execute SyntheticRange
 *   4 = GA106M laptop candidate; SM86 family is known but the exact PCI ID is
 *       not present in the pinned upstream destructive-init allowlist
 * Real states 2/4 deliberately report Unavailable while alpha.3.14 links and
 * executes the unchanged upstream R610 RPC + GMMU v2 primitives. BAR/GSP-RM
 * writes remain a separate hardware-gated milestone. */
impl StageExecutor for BareMetalGa10xExecutor {
    fn kind(&self) -> ExecutorKind {
        ExecutorKind::Gpu
    }

    fn supports(&self, work: StageWork) -> bool {
        matches!(work, StageWork::SyntheticRange { .. })
    }

    fn execute(&mut self, request: StageRequest) -> Result<StageOutput, ExecutorError> {
        if !self.supports(request.work) {
            return Err(ExecutorError::Unsupported);
        }
        if ga10x_probe_state() != 3 {
            return Err(ExecutorError::Unavailable);
        }
        let items = match request.work {
            StageWork::SyntheticRange { items } => items,
        };
        Ok(StageOutput {
            executor: self.kind(),
            value: crn_bm_cpu_work_range(0, items),
            telemetry: ExecutorTelemetry {
                concurrency: 1,
                dispatch_units: 1,
            },
        })
    }
}

#[no_mangle]
pub extern "C" fn crn_bm_ga10x_probe_state() -> u32 {
    ga10x_probe_state()
}

#[no_mangle]
pub extern "C" fn crn_bm_ga10x_device_id() -> u32 {
    #[cfg(not(test))]
    unsafe {
        return crn_bm_ga10x_device_id_raw();
    }

    #[cfg(test)]
    {
        0
    }
}

#[inline(always)]
fn has_request_plan(actions: &[Action]) -> bool {
    actions.iter().any(|action| matches!(action, Action::RequestPlan { .. }))
}

#[inline(always)]
fn has_advance_route(actions: &[Action]) -> bool {
    actions.iter().any(|action| matches!(action, Action::AdvanceRoute { .. }))
}

#[inline(always)]
fn has_request_reservation(actions: &[Action]) -> bool {
    actions
        .iter()
        .any(|action| matches!(action, Action::RequestReservation { .. }))
}

#[inline(always)]
fn has_start_stage(actions: &[Action]) -> bool {
    actions.iter().any(|action| matches!(action, Action::StartStage { .. }))
}

#[inline(always)]
fn has_request_commit(actions: &[Action]) -> bool {
    actions.iter().any(|action| matches!(action, Action::RequestCommit { .. }))
}

fn run_execution_smoke() -> Result<ExecutionSmokeStatus, u32> {
    let local_node = unsafe { RUNTIME.identity().local_node };
    let mut execution = Execution::new(EXECUTION_ID, 1);

    /* Created -> Planning */
    let out = apply_event(&mut execution, ExecutionEvent::Start).map_err(|_| 0x10u32)?;
    if execution.state != ExecutionState::Planning || !has_request_plan(&out.actions) {
        return Err(0x11);
    }

    /* Put one synthetic remote route in front of SELF. The remote reservation
     * is rejected below, proving that route failure increments the epoch and
     * hot-redirects the same Execution to terminal SELF instead of failing it.
     * The real planner is already separately tested; this smoke exercises the
     * reducer-owned route cursor and fallback authority. */
    let routes = RouteSet::new(
        vec![RouteCandidate {
            id: REMOTE_ROUTE_ID,
            target: RouteTarget::Node(NodeId(0xDEAD)),
            cost: Cost::ZERO,
        }],
        Some(RouteCandidate {
            id: SELF_ROUTE_ID,
            target: RouteTarget::Self_,
            cost: Cost::ZERO,
        }),
    );

    let out = apply_event(&mut execution, ExecutionEvent::PlanReady { routes })
        .map_err(|_| 0x12u32)?;
    if execution.state != ExecutionState::Ready || !has_advance_route(&out.actions) {
        return Err(0x13);
    }

    /* Ready -> Reserving on the synthetic remote candidate. */
    let out = apply_event(&mut execution, ExecutionEvent::AdvanceRoute).map_err(|_| 0x14u32)?;
    if execution.state != ExecutionState::Reserving
        || execution.active_route != Some(REMOTE_ROUTE_ID)
        || execution.active_target != Some(RouteTarget::Node(NodeId(0xDEAD)))
        || !has_request_reservation(&out.actions)
    {
        return Err(0x15);
    }

    /* Remote contention is a route failure, not an execution failure. This
     * must invalidate epoch 0 and advance the existing RouteSet to SELF. */
    let out = apply_event(
        &mut execution,
        ExecutionEvent::ReservationRejected {
            route: REMOTE_ROUTE_ID,
            epoch: Epoch(0),
        },
    )
    .map_err(|_| 0x16u32)?;
    if execution.state != ExecutionState::Rerouting
        || execution.epoch != Epoch(1)
        || !has_advance_route(&out.actions)
    {
        return Err(0x17);
    }

    let out = apply_event(&mut execution, ExecutionEvent::AdvanceRoute).map_err(|_| 0x18u32)?;
    if execution.state != ExecutionState::Reserving
        || execution.active_route != Some(SELF_ROUTE_ID)
        || execution.active_target != Some(RouteTarget::Self_)
        || !has_request_reservation(&out.actions)
    {
        return Err(0x19);
    }

    /* Node-local authoritative reservation after hot redirect to SELF. */
    let mut resources = ResourceManager::new(
        local_node,
        ResourceCapacity {
            compute_units: 1,
            memory_units: 4096,
            execution_slots: 1,
        },
    );
    let request = ResourceRequest {
        compute_units: 1,
        memory_units: 4096,
        execution_slots: 1,
    };
    let reservation = resources
        .try_reserve(
            RESERVATION_ID,
            execution.id,
            execution.current_stage,
            SELF_ROUTE_ID,
            execution.epoch,
            request,
        )
        .map_err(|_| 0x20u32)?;

    let lease = Lease {
        id: LEASE_ID,
        execution_id: execution.id,
        route_id: SELF_ROUTE_ID,
        epoch: execution.epoch,
        issued_at: SimTime(0),
        ack_deadline: SimTime(10),
        expires_at: SimTime(1_000),
        state: LeaseState::Active,
    };

    let out = apply_event(
        &mut execution,
        ExecutionEvent::ReservationGranted { reservation, lease },
    )
    .map_err(|_| 0x21u32)?;
    if execution.state != ExecutionState::Running || !has_start_stage(&out.actions) {
        return Err(0x22);
    }
    resources.activate(reservation).map_err(|_| 0x23u32)?;

    /* Execute the stage through the platform-neutral StageExecutor contract.
     * The reducer remains backend-agnostic; this adapter happens to dispatch
     * onto the CRN bare-metal CPU pool. A GA10x executor can implement the same
     * contract without changing Execution state transitions. */
    let request = StageRequest {
        execution_id: execution.id,
        stage: execution.current_stage,
        route: SELF_ROUTE_ID,
        epoch: execution.epoch,
        work: StageWork::SyntheticRange { items: WORK_ITEMS },
    };
    let mut gpu_executor = BareMetalGa10xExecutor;
    let mut cpu_executor = BareMetalCpuExecutor;
    let output = execute_preferred(&mut gpu_executor, &mut cpu_executor, request)
        .map_err(|error| match error {
            ExecutorError::Unsupported => 0x30u32,
            ExecutorError::Unavailable => 0x31u32,
            ExecutorError::Busy => 0x32u32,
            ExecutorError::Failed(code) => 0x3000u32 | (code & 0x0FFF),
        })?;
    let result = output.value;
    let workers_used = output.telemetry.concurrency;
    let chunks = output.telemetry.dispatch_units;
    if result != EXPECTED_RESULT {
        return Err(0x33);
    }
    if output.executor != ExecutorKind::Cpu && output.executor != ExecutorKind::Gpu {
        return Err(0x34);
    }

    /* Snapshot the epoch before taking &mut execution. Rust 1.63's borrow
     * checker does not permit reading a field from the same value while the
     * mutable borrow is already part of the apply_event argument list. */
    let stage_epoch = execution.epoch;
    let out = apply_event(
        &mut execution,
        ExecutionEvent::StageCompleted {
            stage: StageId(0),
            route: SELF_ROUTE_ID,
            epoch: stage_epoch,
        },
    )
    .map_err(|_| 0x40u32)?;
    if execution.state != ExecutionState::Committing || !has_request_commit(&out.actions) {
        return Err(0x41);
    }

    /* Commit is local for this smoke. Once committed, reducer emits the
     * authoritative ReleaseReservation action. */
    let commit_epoch = execution.epoch;
    let out = apply_event(
        &mut execution,
        ExecutionEvent::CommitSucceeded {
            stage: StageId(0),
            epoch: commit_epoch,
        },
    )
     .map_err(|_| 0x42u32)?;

    let mut release_seen = false;
    for action in out.actions.iter() {
        if let Action::ReleaseReservation { reservation: released, .. } = action {
            if *released == reservation {
                resources.release(*released).map_err(|_| 0x43u32)?;
                release_seen = true;
            }
        }
    }

    if !release_seen
        || execution.state != ExecutionState::Completed
        || execution.epoch != Epoch(1)
        || execution.last_committed_stage != Some(StageId(0))
        || resources.pool.reserved.execution_slots != 0
        || resources.pool.active.execution_slots != 0
    {
        return Err(0x44);
    }

    Ok(ExecutionSmokeStatus {
        status: 0,
        state: execution_state_code(execution.state),
        epoch: execution.epoch.0,
        result,
        reserved_slots: resources.pool.reserved.execution_slots,
        active_slots: resources.pool.active.execution_slots,
        committed_stage: execution.last_committed_stage.map(|stage| stage.0).unwrap_or(u32::MAX),
        workers_used,
        chunks,
        executor: output.executor.code(),
    })
}

#[no_mangle]
pub extern "C" fn crn_bm_execution_smoke() -> u32 {
    let status = match run_execution_smoke() {
        Ok(status) => status,
        Err(code) => ExecutionSmokeStatus {
            status: code,
            state: 0xFFFF_FFFF,
            epoch: 0,
            result: 0,
            reserved_slots: u32::MAX,
            active_slots: u32::MAX,
            committed_stage: u32::MAX,
            workers_used: 0,
            chunks: 0,
            executor: 0,
        },
    };
    unsafe {
        EXEC_SMOKE = status;
        EXEC_SMOKE.status
    }
}

#[no_mangle]
pub extern "C" fn crn_bm_execution_smoke_state() -> u32 {
    unsafe { EXEC_SMOKE.state }
}

#[no_mangle]
pub extern "C" fn crn_bm_execution_smoke_epoch() -> u64 {
    unsafe { EXEC_SMOKE.epoch }
}

#[no_mangle]
pub extern "C" fn crn_bm_execution_smoke_result() -> u64 {
    unsafe { EXEC_SMOKE.result }
}

#[no_mangle]
pub extern "C" fn crn_bm_execution_smoke_reserved_slots() -> u32 {
    unsafe { EXEC_SMOKE.reserved_slots }
}

#[no_mangle]
pub extern "C" fn crn_bm_execution_smoke_active_slots() -> u32 {
    unsafe { EXEC_SMOKE.active_slots }
}

#[no_mangle]
pub extern "C" fn crn_bm_execution_smoke_committed_stage() -> u32 {
    unsafe { EXEC_SMOKE.committed_stage }
}

#[no_mangle]
pub extern "C" fn crn_bm_execution_smoke_workers_used() -> u32 {
    unsafe { EXEC_SMOKE.workers_used }
}

#[no_mangle]
pub extern "C" fn crn_bm_execution_smoke_chunks() -> u32 {
    unsafe { EXEC_SMOKE.chunks }
}

#[no_mangle]
pub extern "C" fn crn_bm_execution_smoke_executor() -> u32 {
    unsafe { EXEC_SMOKE.executor }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn baremetal_cpu_executor_is_stable() {
        let mut executor = BareMetalCpuExecutor;
        let out = executor.execute(StageRequest {
            execution_id: EXECUTION_ID,
            stage: StageId(0),
            route: SELF_ROUTE_ID,
            epoch: Epoch(1),
            work: StageWork::SyntheticRange { items: WORK_ITEMS },
        }).unwrap();
        let result = out.value;
        let workers = out.telemetry.concurrency;
        let chunks = out.telemetry.dispatch_units;
        assert_eq!(out.executor, ExecutorKind::Cpu);
        assert_eq!(result, EXPECTED_RESULT);
        assert_eq!(workers, 1);
        assert_eq!(chunks, 64);
    }

    #[test]
    fn range_partition_matches_serial_reference() {
        let mut acc = 0u64;
        for start in (0..WORK_ITEMS).step_by(257) {
            let end = core::cmp::min(start + 257, WORK_ITEMS);
            acc = acc.wrapping_add(crn_bm_cpu_work_range(start, end));
        }
        assert_eq!(acc, EXPECTED_RESULT);
    }

    #[test]
    fn reducer_and_reservation_smoke_completes_without_leak() {
        crn_bm_runtime_init();
        crn_bm_runtime_mark_self_ready();
        assert_eq!(crn_bm_execution_smoke(), 0);
        assert_eq!(crn_bm_execution_smoke_state(), 9);
        assert_eq!(crn_bm_execution_smoke_epoch(), 1);
        assert_eq!(crn_bm_execution_smoke_result(), EXPECTED_RESULT);
        assert_eq!(crn_bm_execution_smoke_reserved_slots(), 0);
        assert_eq!(crn_bm_execution_smoke_active_slots(), 0);
        assert_eq!(crn_bm_execution_smoke_committed_stage(), 0);
        assert_eq!(crn_bm_execution_smoke_workers_used(), 1);
        assert_eq!(crn_bm_execution_smoke_chunks(), 64);
        assert_eq!(crn_bm_execution_smoke_executor(), ExecutorKind::Cpu.code());
    }
}
