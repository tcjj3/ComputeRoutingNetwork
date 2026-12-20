# ComputeRoutingNetwork (CRN)

A fault-tolerant heterogeneous compute-routing fabric built around a small set of invariants:

- execution lifetime is longer than route lifetime;
- route failure is not execution failure;
- stale epochs never commit;
- SELF is a terminal fallback semantic, not a localhost alias;
- remote waits must be bounded;
- planning is advisory, field reservation is authoritative;
- authoritative resource allocation never oversubscribes node capacity;
- reservation rejection is route contention, not terminal execution failure.

> **Development status (2026-12-16): temporarily suspended.**  
> alpha.3.19 is the last confirmed hardware-tested milestone. Development was interrupted during the transition to alpha.3.20; see [DEVELOPMENT_PAUSE.md](DEVELOPMENT_PAUSE.md) for the documented reason, incident sequence and resumption plan.

## Current milestone: v0.1-alpha.3.19

Implemented:

- `crn-types`: `no_std` stable IDs, virtual time, route targets, reservation references and validated cost wrapper;
- `crn-boot-abi`: frozen `#[repr(C)]` UEFI-loader -> ELF handoff ABI;
- `crn-core`: `no_std + alloc` execution reducer, epoch fencing, route invalidation, reducer-owned RouteSet progress, reservation-aware execution authority;
- `crn-planner`: `no_std + alloc` deterministic greedy feasibility/cost planner using compute + transfer + risk;
- `crn-resources`: `no_std + alloc` atomic node-local reservations, reserved/active accounting, activation, release and revocation;
- `crn-executor`: `no_std` platform-neutral `StageExecutor` contract shared by CPU/GPU/hosted/bare-metal backends;
- `crn-runtime-core`: platform-neutral runtime shell shared by hosted and bare-metal node families;
- `crn-simulator`: hosted/std deterministic discrete-event queue, concurrent executions, automatic planning, authoritative reservation contention, node-down chaos and ghost-primary failover.

Alpha.3's main correctness boundary is deliberately narrow: resource allocation is authoritative and atomic, while planner snapshots remain advisory. Two executions may both plan for the same node; only the node-local reservation manager decides which one actually receives capacity. A rejected execution hot-redirects to its next route instead of failing.

Alpha.3.1 froze the platform boundary before queue-aware work continues. Core logical crates no longer depend on `std`; Linux/Windows/mobile hosted adapters and the dedicated bare-metal ELF runtime provide platform services around the same runtime core.

Alpha.3.2 adds the first real freestanding x86-64 artifact. It follows the pinned MIT-licensed `alesha-pro/llm.asm` dual-container pattern: a canonical static ELF64 for the custom UEFI loader, plus an ELF32 Multiboot-1 wrapper for QEMU/GRUB smoke testing. The smoke runtime performs its own long-mode transition, private stack setup and COM1 output and reaches `SELF_READY` without Linux/Windows.

## Test

```bash
cargo test --workspace
```

Important scenarios now cover:

- stale epoch result rejection;
- terminal execution non-resurrection;
- stale reservation grants being released instead of leaking resources;
- SELF remaining the last route;
- deterministic event ordering and planner output;
- locality/transfer cost affecting route choice;
- atomic reservation without oversubscription;
- reserved -> active -> released accounting;
- two concurrent executions competing for one slot, with the loser hot-redirecting;
- completed executions leaving no live reservation;
- automatic ghost-primary failover after NodeDown;
- terminal NoFeasibleRoute only when SELF is also infeasible.

## Rust compatibility

The project currently uses the real test host as its compatibility floor: Rust 1.63 / edition 2021. Keep the portable core free of newer conveniences unless the MSRV is intentionally raised.

## Milestone check

```bash
./scripts/check-alpha3.19.sh
```

Normal UEFI boot:

```bash
./scripts/run-uefi-qemu.sh
```

Deliberate exception-path smoke test:

```bash
./scripts/run-uefi-fault-qemu.sh
```

Read-only ACPI/PCIe discovery fixture:

```bash
./scripts/run-uefi-discovery-qemu.sh
```





## v0.1-alpha.3.18 — GA106M FWSEC launch plan

Consumes alpha.3.17's real VBIOS FWSEC descriptor, reads the matching GSP
ucode fuse selector, and derives the exact RSA-3K signature index/offset using
the pinned llm.asm `ga10x_m1.inc` algorithm.  No Falcon reset or firmware
execution occurs in this milestone.

## v0.1-alpha.3.17 — GA106M FWSEC descriptor discovery

Alpha.3.17 deliberately stops one boundary before secure-firmware execution.
After the T58 GA106M preflight passes, CRN copies the read-only 1 MiB VBIOS PROM
window into ordinary RAM and calls the exact pinned upstream `vbios_fwsec()`
parser from `llm.asm`.  CRN records the BIT offset, FALCON_UCODE_DESC_V3 offset,
stored-image/DMEM/interface offsets, ucode id, engine mask and signature metadata,
then restores the original PCI command.  It does **not** reset or start Falcon,
upload FWSEC/GSP firmware, issue GPU DMA, or create GPU channels.

Mock/QEMU discovery uses a minimal synthetic PCI ROM that is accepted by the
same upstream parser, so the test exercises the imported parser rather than a
second CRN implementation.

```bash
./scripts/check-alpha3.17.sh
./scripts/test-uefi-ga10x-fwsec-discovery-mock-qemu.sh
GPU_MOBILE_WRITE=1 ./scripts/build-ga10x-fwsec-discovery-real.sh
```

On a real T58, keep the already-validated ESP loader and replace only
`\\CRN\\RUNTIME.ELF` with `crn-ga10x-fwsec-discovery-runtime.elf64`.

## v0.1-alpha.3.16 — GA10x / GA106M firmware preflight

Alpha.3.16 follows the T58 real-hardware alpha.3.15 pass with a bounded firmware
preflight. It temporarily reuses the proven reversible PCI command enable, reads
GA10x BAR0 firmware/security state, scans the first 1 MiB PROM window for a valid
55AA + PCIR VBIOS image, and restores the original command. `BADFxxxx` FSP/WPR2
reads are recorded as privilege-boundary state rather than misclassified as a
preflight failure. No FWSEC/GSP firmware upload, DMA, GPU page programming or
compute channel is introduced.

Build the T58 preflight runtime with:

```bash
GPU_MOBILE_WRITE=1 ./scripts/build-ga10x-preflight-real.sh
```

The existing ESP loader remains fixed; replace only `\CRN\RUNTIME.ELF`.

## v0.1-alpha.3.15.1 — real-hardware GOP diagnostic mirror

Alpha.3.15.1 keeps the reversible GA10x write policy unchanged and adds an
OS-free real-hardware diagnostic surface. The UEFI handoff framebuffer is
validated after ExitBootServices, mapped into the CRN-owned page tables even
when it lives above the normal 16-GiB bootstrap window, and used to render a
fixed GA10x summary page. The page reports GPU ID/BDF/BAR0, probe/substrate
state and every reversible write-gate readback, then appends `SELF READY`.
Serial remains the authoritative QEMU oracle; the GOP page exists so laptops
without a usable COM1 path are still diagnosable. No additional GPU writes are
introduced by this milestone.

Build a read-only real-hardware image first:

```bash
./scripts/build-ga10x-readonly-real.sh
```

The build also exports `crn-ga10x-loader.efi` and a named runtime ELF for an
existing ESP. The loader always opens `\CRN\RUNTIME.ELF`, so the firmware boot
entry can stay fixed while the runtime file is replaced between test stages.

After that screen path is confirmed, build the existing reversible write gate:

```bash
GPU_MOBILE_WRITE=1 ./scripts/build-ga10x-writegate-real.sh
```

## v0.1-alpha.3.15 — reversible GA10x write gate

Alpha.3.15 crosses the first real NVIDIA write boundary without entering
firmware bring-up. A qualified GA10x function has its original PCI command
saved, Memory Space + Bus Master are enabled and verified, `NV_PMC_BOOT_0` is
read through BAR0, and the original PCI command is restored and verified.
GA106M laptop candidates require an additional explicit `GPU_MOBILE_WRITE=1`
opt-in. QEMU exercises the exact enable/readback/restore body against synthetic
config/BAR storage. VBIOS, FWSEC, GSP-RM and compute channels remain deferred.

QEMU reversible-write smoke:

```bash
./scripts/test-uefi-ga10x-writegate-qemu.sh
```

Real-hardware diagnostic image (pinned desktop/workstation IDs only by default):

```bash
./scripts/build-ga10x-writegate-real.sh
```

For an explicitly accepted GA106M laptop candidate:

```bash
GPU_MOBILE_WRITE=1 ./scripts/build-ga10x-writegate-real.sh
```

## v0.1-alpha.3.5 — ACPI + PCIe discovery

The bare-metal runtime now walks the validated ACPI handoff into XSDT/RSDT,
locates and validates MCFG, marks the ECAM aperture uncacheable in CRN-owned
page tables, and performs bounded read-only PCIe function enumeration. The
first functions are reported over COM1 together with summary counts for NVIDIA,
network, display and xHCI candidates. No BAR sizing, config-space writes, bus
master enablement or DMA occurs in this milestone.

## v0.1-alpha.3.4 — Bare-metal hardening

The working UEFI/ELF ownership boundary is now hardened for real hardware:
32-vector exception IDT with COM1 fault reports, dynamic UEFI memory-map
buffering, validated ACPI RSDP handoff and GOP framebuffer diagnostics.

## v0.1-alpha.3.3 — Native UEFI -> CRN ELF

The bare-metal path now has a real UEFI loader derived from the pinned
`llm.asm` loader strategy:

```text
UEFI firmware
  -> \\EFI\\BOOT\\BOOTX64.EFI
  -> load \\CRN\\RUNTIME.ELF PT_LOAD segments
  -> CRN BootInfo v1
  -> ExitBootServices (stale-key retry)
  -> crn_entry64
  -> CRN-owned stack + CR3
  -> SELF_READY
```

The Multiboot/QEMU path remains a parallel smoke path for fast bootstrap
regression testing. The UEFI path is the dedicated-hardware path.

## v0.1-alpha.3.4 runtime ownership checks

After `ExitBootServices`, the ELF installs its own GDT/IDT/stack/CR3. A deliberate
`UD2` build can verify that #UD is trapped by CRN and reported over COM1 rather
than producing a silent triple fault.



## v0.1-alpha.3.7 — NIC + CRN L2 JOIN

The bare-metal runtime now records a transitional virtio-net PCI function during the existing MCFG/ECAM discovery pass, configures its legacy polled virtqueues after SMP bring-up, and performs one bounded CRN HELLO/WELCOME exchange over raw Ethernet. The queue layout and QEMU raw-Ethernet socket test technique are adapted from `llm.asm/shared/net`. Network failure remains non-terminal because SELF remains usable.

Automated network smoke:

```bash
./scripts/test-uefi-network-qemu.sh
```

## v0.1-alpha.3.6 — SMP bring-up

The bare-metal runtime now follows the pinned `llm.asm/02-baremetal-os/smp.asm` substrate for CPU bring-up:

- ACPI MADT discovery and checksum-validated table traversal
- xAPIC MMIO discovery from `IA32_APIC_BASE`
- fixed low-memory `0x8000` 16→32→64-bit AP trampoline
- targeted INIT-SIPI-SIPI to MADT-listed APs
- one private 32 KiB stack per AP
- permanent CRN GDT/IDT on every AP
- atomic online count with bounded 150 ms wait

Alpha.3.6 intentionally parks APs after bring-up. CRN work dispatch is deferred to the next SMP milestone so boot correctness remains independently testable.


## v0.1-alpha.3.8 — routed IPv4/UDP + DHCP reuse

Alpha.3.8 keeps the alpha.3.7 virtio-net DMA substrate and links the pinned
`llm.asm/shared/net/netstack.asm` and `dhcp.asm` **unchanged** through a tiny
`nic_send`/`nic_recv`/`nic_mac` ABI adapter. The deterministic QEMU fixture
acts as a DHCP server and one-hop gateway, then accepts the same CRN1
HELLO/WELCOME payload over UDP at an off-subnet address. This proves ARP,
IPv4, gateway selection, UDP and DHCP without growing a second CRN IP stack.

Preparation/test:

```bash
sudo apt install nasm
./scripts/fetch-llm-asm.sh
./scripts/check-alpha3.8.sh
./scripts/test-uefi-ip-qemu.sh
```

Network failure remains non-terminal; `SELF_READY` is still the terminal local
fallback path.


## v0.1-alpha.3.9 — Rust runtime core in the ELF

The freestanding image can now link `crn-runtime-core` through a tiny C-ABI bridge. Bare-metal hardware readiness drives the same platform-neutral runtime phases used by hosted implementations.


## v0.1-alpha.3.10 — first reducer-backed bare-metal execution

The freestanding ELF now runs one real one-stage CRN `Execution` through
`crn-core::apply_event`, an authoritative `crn-resources::ResourceManager`, a
deterministic CPU stage body and commit. The reducer-generated reservation
release is applied before the smoke is accepted. A small monotonic bootstrap
allocator exists only to let the existing `no_std + alloc` core execute without
libc; it is intentionally not the final memory manager.

Automated smoke:

```bash
./scripts/check-alpha3.10.sh
./scripts/test-uefi-execution-qemu.sh
```


## v0.1-alpha.3.11 — bare-metal CPU worker pool

The APs no longer park immediately after SMP bring-up. The pool reuses the
pinned `llm.asm/02-baremetal-os/smp.asm` generation/barrier shape: one
generation counter, 64-byte per-CPU completion slots, BSP participation and
`lock xadd` dynamic chunks. For the smoke workload each online CPU receives a
mandatory first chunk, then steals from the shared queue, so AP participation
is observable while the remainder stays load-balanced.

The reducer-backed SELF stage now dispatches its deterministic CPU body through
that pool. On the QEMU `-smp 4` fixture the expected result is
`0x7B099F04A36478DD`, with `workers=4`, `chunks=64`, epoch still bumped to 1 by
the preceding synthetic remote reservation rejection, and reservation usage
returning to zero after commit.

Automated smoke:

```bash
./scripts/check-alpha3.11.sh
./scripts/test-uefi-workerpool-qemu.sh
```


## v0.1-alpha.3.12 — platform-neutral StageExecutor boundary

The reducer no longer calls the bare-metal CPU pool as an implicit stage body.
A new `no_std` `crn-executor` crate defines `StageRequest`, `StageWork`,
`StageOutput`, `ExecutorTelemetry` and the `StageExecutor` trait. The existing
bare-metal CPU pool is now an adapter implementing that contract.

The reducer still owns Execution/epoch/reservation/commit authority; the executor
only performs the already-authorized stage body. This is the seam where a future
GA10x/SM86 executor can be attached without introducing GPU branches into
`crn-core`.

Automated smoke:

```bash
./scripts/check-alpha3.12.sh
./scripts/test-uefi-stage-executor-qemu.sh
```

Expected `executor=1` denotes the CPU backend. The execution result and resource
cleanup remain identical to alpha.3.11.


## v0.1-alpha.3.13 — GA10x executor probe + fallback chain

The executor boundary now has a real two-backend shape. `execute_preferred()`
tries a GA10x executor first and falls back to the existing CPU executor only
when the primary reports `Unsupported` or `Unavailable`; `Busy` and backend
`Failed` remain visible instead of being silently hidden.

The real-hardware path is intentionally read-only in this milestone. PCIe
discovery remembers the first NVIDIA display function and `ga10x_exec.S`
classifies its `device:vendor` dword against the pinned
`llm.asm@80a76a9e.../00-engine/baremetal/drivers/nvidia_ga10x/pci_ids.inc`
table. Probe state `2` means a known GA10x candidate is present, but no PCI
command write, BAR sizing, MMIO, GSP-RM upload, GMMU setup or channel creation
is attempted yet.

Two QEMU regressions separate CRN executor semantics from real NVIDIA hardware:

```bash
./scripts/check-alpha3.13.sh
./scripts/test-uefi-ga10x-fallback-qemu.sh
./scripts/test-uefi-ga10x-executor-mock-qemu.sh
```

Normal QEMU has no NVIDIA device and must report `gpu.ga10x.probe=0` then
`executor=1` (CPU fallback). The explicit `GPU_MOCK=1` build reports probe state
`3` and must complete the same reducer-backed stage with `executor=2`. The mock
executes only the deterministic synthetic work body; it is not evidence of real
GPU compute. The next milestone replaces mock-ready with the pinned upstream
GSP-RM/GMMU/compute-channel substrate.


## Alpha.3.14 GA10x substrate boundary

Alpha.3.14 links the pinned upstream `llm.asm` R610 RPC transport helpers and
GMMU v2 page-table builder unchanged into the CRN freestanding ELF. The QEMU
smoke executes both components against synthetic in-memory fixtures and must
print `gpu.substrate.upstream=0x3`. This is intentionally not a claim that QEMU
emulates an NVIDIA GPU. Real PCI/BAR/GSP-RM writes remain disabled.

The probe also distinguishes GA106M RTX 3060 Laptop/Mobile candidate PCI IDs
(`2520`, `2521`, `2560`, `2561`) from the exact pinned-upstream desktop allowlist.
Those mobile IDs are classified as experimental candidates rather than silently
promoted to upstream-validated hardware.

```bash
./scripts/test-uefi-ga10x-substrate-qemu.sh
```

For a real machine, a pinned upstream read-only NVIDIA probe can be built with:

```bash
./scripts/build-upstream-ga10x-nvprobe.sh
```


### alpha.3.16.1 real-hardware loader hotfix

The separately loaded CRN runtime is linked into the dedicated physical window
`0x04000000..0x08000000` (64..128 MiB).  The earlier 1 MiB base was inherited
from the upstream monolithic bare-metal image and proved too fragile on the
T58/Insyde UEFI memory map: a small alpha.3.16 runtime growth crossed into a
firmware-owned low-memory page and `AllocatePages(AllocateAddress)` failed.
The runtime still executes identity-mapped, so no runtime ABI changes are
required.


## v0.1-alpha.3.19 — GA106M FWSEC-FRTS launch-image preparation

Consumes the real alpha.3.18 fuse/signature plan, reuses pinned upstream
`gsp_fw_heap_size()`, `wpr_layout()` and `fwsec_frts()`, stages the VBIOS
FWSEC image plus the selected RSA-3K signature in ordinary RAM, and reports
the exact WPR2/FRTS launch layout. It deliberately stops before Falcon reset,
DMA or execution.
