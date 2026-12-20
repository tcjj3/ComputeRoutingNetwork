# CRN Roadmap

## v0.1 Routing Core Simulator

- [x] alpha.1: reducer, epoch fencing, RouteSet/SELF, deterministic event queue
- [x] alpha.2: deterministic greedy planner + automatic RouteSet + NodeDown chaos
- [x] alpha.3: atomic reservation + concurrent executions
- [x] alpha.3.1: no_std runtime portability split + pinned llm.asm bare-metal substrate
- [x] alpha.3.2: first freestanding x86-64 CRN ELF + BootInfo v1 + QEMU/GRUB wrapper
- [x] alpha.3.3: llm.asm-derived BOOTX64.EFI -> CRN BootInfo -> canonical ELF64
- [x] alpha.3.4: bare-metal hardening — IDT/fault reports + dynamic mmap + ACPI/GOP diagnostics
- [x] alpha.3.5: ACPI/XSDT/MCFG + bounded read-only PCIe discovery
- [x] alpha.3.6: ACPI MADT + xAPIC INIT-SIPI-SIPI SMP bring-up
- [x] alpha.3.7: polled virtio-net DMA rings + bounded CRN L2 HELLO/WELCOME join
- [x] alpha.3.8: pinned llm.asm ARP/IPv4/UDP/DHCP + routed CRN UDP JOIN
- [x] alpha.3.9: link `crn-runtime-core` into the freestanding ELF and drive real runtime phases
- [x] alpha.3.10: reducer + epoch + authoritative reservation + CPU stage + commit inside the freestanding ELF
- [x] alpha.3.11: multi-core bare-metal CPU worker pool
- [x] alpha.3.12: platform-neutral StageExecutor boundary over the proven CPU pool
- [x] alpha.3.13: GA10x executor probe + CPU fallback chain; real GA106M identification
- [x] alpha.3.14: pinned GA10x R610/GMMU substrate
- [x] alpha.3.15: reversible GA10x write gate on target hardware
- [x] alpha.3.15.1: real-hardware GOP diagnostic mirror
- [x] alpha.3.16: GA10x/GA106M firmware preflight
- [x] alpha.3.17: GA106M FWSEC descriptor discovery
- [x] alpha.3.18: GA106M FWSEC launch plan / real fuse-signature selection
- [x] alpha.3.19: GA106M FWSEC-FRTS launch-image preparation; last confirmed hardware-tested milestone
- [ ] alpha.3.20: FWSEC/Falcon execution boundary — development suspended before completion; see [resume state](RESUME.md)
- [ ] alpha.4: queue-aware cost + anti-herd routing
- [ ] alpha.5: object-aware routing simulator
- [ ] alpha.6: limited lookahead + region compiler
- [ ] alpha.7: pipeline runtime
- [ ] alpha.8: dynamic batching
- [ ] beta.1: large seeded chaos runs + correctness freeze

## v0.2 Living Fabric

Two real Linux nodes, real transport, real reservation, simple distributed MATMUL, hot redirect on unplug.

## Later milestones

- v0.3 distributed inference / llama.cpp backend
- v0.4 resumable sessions / token commit / KV recovery
- v0.5 resource governance / QoS / preemption
- v0.6 topology compiler
- v0.7 kernel fabric
- v0.8 bare-metal CPU node
- v0.9 bare-metal SM86 GPU
- v1.0 heterogeneous compute fabric

### v0.1-alpha.3.3 — Native UEFI -> ELF handoff

- [x] PE32+ `BOOTX64.EFI`
- [x] ELF64 `PT_LOAD` loader
- [x] CRN BootInfo v1 handoff
- [x] `ExitBootServices` retry loop
- [x] CRN-owned stack and private CR3 after handoff
- [x] real OVMF execution (verified: UEFI -> ELF -> private CR3 -> SELF_READY)

### v0.1-alpha.3.4 — Bare-metal hardening

- [x] 32-vector exception IDT before private paging
- [x] COM1 exception report: vector / RIP / error / CR2
- [x] compile-time `UD2` fault-smoke path
- [x] dynamically growing UEFI memory-map buffer below 1 GiB
- [x] validated ACPI RSDP checksum before BootInfo flagging
- [x] GOP framebuffer capture into BootInfo v1
- [x] real OVMF normal + fault-path execution (verified: SELF_READY and #UD vector 6 report)


### v0.1-alpha.3.5 — ACPI + PCIe discovery

- [x] 16 GiB CRN bootstrap identity map matching the pinned llm.asm substrate
- [x] XSDT with RSDT fallback and SDT checksum validation
- [x] MCFG discovery and allocation-table validation
- [x] ECAM aperture marked UC in CRN-owned 2 MiB page tables
- [x] bounded read-only PCIe enumeration (512 functions max)
- [x] COM1 function samples + NVIDIA/network/display/xHCI summary counters
- [x] real OVMF discovery execution (verified: MCFG/ECAM + net/display/xHCI classification)


### v0.1-alpha.3.6 — SMP bring-up

Bring AP cores from firmware reset state into the same CRN long-mode environment as the BSP, then park them after an atomic online announcement. No worker scheduling yet.

- [x] real OVMF/QEMU `-smp 4` execution (verified: 4/4 CPUs online)

### v0.1-alpha.3.7 — NIC + CRN L2 JOIN

- [x] reuse upstream virtio-net legacy queue shape instead of inventing another NIC model
- [x] record virtio-net ECAM function during CRN PCI discovery
- [x] polled RX/TX virtqueues with DMA buffers below 4 GiB
- [x] raw Ethernet CRN HELLO/WELCOME v1 smoke protocol
- [x] host peer and deterministic QEMU socket-netdev harness
- [x] real QEMU HELLO/WELCOME execution (verified: NETWORK_READY + host WELCOME)


### v0.1-alpha.3.8 — Routed IPv4/UDP transport

- [x] keep alpha.3.7 virtio-net HAL and expose `nic_send` / `nic_recv` / `nic_mac`
- [x] link pinned upstream `shared/net/netstack.asm` unchanged
- [x] link pinned upstream `shared/net/dhcp.asm` unchanged
- [x] CRN1 payload remains transport-neutral across raw L2 and UDP
- [x] deterministic host fixture provides DHCP, gateway ARP and off-subnet UDP peer
- [x] real QEMU routed JOIN execution (verified: DHCP + gateway ARP + off-subnet UDP JOIN)


### v0.1-alpha.3.9 — Rust runtime core in the ELF

- [x] real QEMU phase progression (verified: Bootstrap -> SelfReady -> ControlReady -> Routable)


### v0.1-alpha.3.10 — reducer-backed bare-metal execution

- [x] real `Execution` reaches `Completed` inside the freestanding ELF
- [x] remote reservation rejection bumps epoch 0 -> 1 before SELF execution
- [x] authoritative reservation transitions reserved -> active -> released
- [x] deterministic CPU stage result matches `0x5A0B946A7E6B9FEF`
- [x] zero reserved/active execution slots after commit
- [x] real QEMU execution smoke


### v0.1-alpha.3.11 — bare-metal CPU worker pool

- [x] APs remain in a reusable generation-driven worker loop after SMP bring-up
- [x] 64-byte per-CPU completion/partial slots avoid false sharing
- [x] BSP participates in the same work pool
- [x] mandatory first chunk proves every online CPU executes real work
- [x] remaining chunks use `lock xadd` dynamic claiming derived from pinned llm.asm SMP
- [x] reducer-backed SELF execution consumes the worker-pool result before commit
- [x] real QEMU `-smp 4` smoke: workers=4, chunks=64, deterministic result, zero resource leak


### v0.1-alpha.3.12 — StageExecutor boundary

- [x] `crn-executor` is `no_std` and contains no platform API
- [x] stage request carries execution/stage/route/epoch identity
- [x] executor output reports backend kind plus generic telemetry
- [x] bare-metal CPU pool implements the same `StageExecutor` contract
- [x] reducer remains backend-agnostic and commits only after executor success
- [x] real QEMU smoke: executor=CPU, workers=4, chunks=64, deterministic result, zero resource leak


### v0.1-alpha.3.13 — GA10x executor probe + fallback chain

- [x] `ExecutorError::Unavailable` distinguishes absent backend from unsupported work
- [x] generic `execute_preferred(primary, fallback, request)` keeps reducer backend-agnostic
- [x] first NVIDIA display function retained from the existing read-only PCIe scan
- [x] pinned llm.asm GA10x PCI-ID table mirrored as read-only classification constants
- [x] no real-hardware PCI/MMIO writes in the alpha.3.13 GA10x probe
- [x] real QEMU no-GPU regression: GA10x unavailable -> CPU executor
- [x] explicit QEMU GPU mock regression: GPU executor -> reducer commit -> release
- [x] real T58 probe: `10DE:2520` GA106M, BDF `01:00.0`, BAR0 `0x81000000`

Real GSP-RM/GMMU/compute-channel initialization is deferred to the next
milestone so executor-selection correctness and hardware bring-up remain
independently diagnosable.

### v0.1-alpha.3.14 — pinned GA10x R610/GMMU substrate

- [x] exact pinned `r610_rpc.asm` linked into CRN ELF
- [x] exact pinned `gmmu_v2.asm` linked into CRN ELF
- [x] R610 wire/validate round trip executes inside freestanding CRN runtime
- [x] GMMU init/map/walk round trip executes inside freestanding CRN runtime
- [x] real QEMU smoke reports `gpu.substrate.upstream=0x3`
- [x] pinned upstream read-only NVIDIA probe EFI builds successfully
- [x] real T58 read-only probe: `10DE:2520`, BAR0 `0x81000000`, PMC_BOOT_0 `0xB76000A1`


### v0.1-alpha.3.15.1 — real-hardware GOP diagnostic mirror

- [x] render a fixed uppercase GA10x summary directly into the GOP framebuffer
- [x] work after `ExitBootServices` with no firmware calls
- [x] preserve serial output as the QEMU/test oracle
- [x] map a high framebuffer with at most two dedicated 1-GiB identity windows
- [x] mark low framebuffer pages UC before diagnostics
- [x] show device/BDF/BAR0/probe/substrate and every write-gate readback
- [x] retain the summary while later network diagnostics continue
- [x] append `SELF READY` on the framebuffer at terminal local readiness
- [x] T58 read-only CRN GOP diagnostic confirms `10DE:2520`, BDF `01:00.0`, BAR0 `0x81000000`
- [x] T58 reversible write gate: status `0xF`, reason `0`, command `0x0000 -> 0x0006 -> 0x0000`, PMC `0xB76000A1`

### v0.1-alpha.3.15 — reversible GA10x write gate

- [x] write policy is compile-time gated (`GPU_WRITE=1`)
- [x] GA106M mobile candidates require separate `GPU_MOBILE_WRITE=1` opt-in
- [x] save original PCI command before any NVIDIA config write
- [x] enable Memory Space + Bus Master exactly as the pinned upstream probe does
- [x] verify command readback
- [x] mark first 16 MiB BAR0 aperture UC before MMIO fingerprint
- [x] read and validate `NV_PMC_BOOT_0`
- [x] restore and verify original PCI command before returning
- [x] QEMU mock executes the same write/readback/restore body without emulating NVIDIA
- [x] real T58 reversible write-gate test (`10DE:2520`, `PMC_BOOT_0=B76000A1`, restore verified)

FWSEC/GSP-RM upload remains deferred until the reversible gate succeeds on the
target GPU.



### v0.1-alpha.3.16 — GA10x / GA106M firmware preflight

- [x] preserve the proven alpha.3.15 reversible PCI command boundary
- [x] record `PMC_BOOT_0`, `PMC_BOOT_42`, VRAM size and GSP HWCFG2
- [x] record FSP/WPR2/FSP-queue PRI errors as a descriptive privilege mask
- [x] scan the first 1 MiB PROM window for `55AA` + `PCIR` without firmware upload
- [x] restore and verify the original PCI command on every completed path
- [x] QEMU mock path models GA10x firmware state and a valid VBIOS header
- [x] T58 preflight reports status `0xFF`, reason `0`, `VBIOS=0`, `PCIR=0x170`

FWSEC execution remains deferred.  Alpha.3.17 first reuses the pinned upstream
VBIOS/FWSEC parser so GA106M descriptor layout and signature metadata are known
before any Falcon execution.

### v0.1-alpha.3.17 — GA106M FWSEC descriptor discovery

- [x] copy the bounded 1 MiB VBIOS PROM window into ordinary RAM
- [x] reuse pinned upstream `vbios_fwsec()` instead of duplicating the parser
- [x] report BIT / FALCON_UCODE_DESC_V3 / stored-image / DMEM / interface offsets
- [x] report ucode id, engine mask, signature mask and signature count
- [x] restore and verify the original PCI command
- [x] mock ROM exercises the exact upstream parser under QEMU
- [x] T58 `10DE:2520` descriptor discovery returns status `0xFF`, reason `0`

Falcon reset, FWSEC execution and GSP-RM boot move to alpha.3.18 after the real
GA106M descriptor/signature layout is observed.

### v0.1-alpha.3.18 — GA106M FWSEC launch plan

- read the per-ucode GSP fuse selector;
- derive upstream-compatible fuse version;
- select and bounds-check the matching 384-byte RSA-3K signature;
- restore PCI command;
- no Falcon reset/execute yet.



### v0.1-alpha.3.19 — GA106M FWSEC-FRTS launch-image preparation

- [x] consume alpha.3.18 real fuse/signature selection
- [x] reuse pinned upstream `gsp_fw_heap_size()` and `wpr_layout()`
- [x] sample/decode the GA10x VGA workspace register
- [x] stage the real VBIOS FWSEC stored image in ordinary RAM
- [x] patch FRTS through pinned upstream `fwsec_frts()`
- [x] patch and verify the selected 384-byte RSA-3K signature
- [x] restore the original PCI command
- [x] T58 `10DE:2520` FWSEC-FRTS prepare returns status `0xFF`, reason `0`

Falcon reset, DMA and execution remain deferred. The staged launch image and WPR2/FRTS layout were verified on the target GA106M; alpha.3.19 is the last confirmed hardware-tested milestone before development suspension. See [`DEVELOPMENT_PAUSE.md`](../DEVELOPMENT_PAUSE.md).
