# llm.asm bare-metal substrate adoption

CRN does not reimplement already-proven x86-64 bare-metal machinery when the
pinned `llm.asm` revision provides a suitable implementation.

Pinned upstream revision: `80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5`.
License: MIT.

## Adopt / derive

Alpha.3.2 derived the minimal boot/linker/COM1 smoke substrate from the pinned revision. Alpha.3.3 adds the native UEFI -> ELF handoff by adapting the same upstream firmware/ELF control flow rather than replacing it with a new boot architecture.

| Upstream path | CRN use |
| --- | --- |
| `02-baremetal-os/uefi_loader.asm` | UEFI PE32+ loader, ELF64 validation/PT_LOAD loading, final memory-map + ExitBootServices handoff |
| `02-baremetal-os/uefi_handoff.inc` | Handoff pattern; CRN will replace model/MB1-specific fields with a versioned CRN BootInfo ABI |
| `02-baremetal-os/linker.ld` | Initial static freestanding ELF layout (RX/RW PT_LOAD split) |
| `02-baremetal-os/boot.asm` | 64-bit UEFI entry pattern, private paging/GDT/IDT, CPU feature enablement |
| `02-baremetal-os/smp.asm` | ACPI MADT discovery and INIT-SIPI-SIPI AP bring-up |
| `00-engine/baremetal/hal/net_ops.inc` + `net/*` | Bare-metal Ethernet/ARP/IPv4/ICMP/UDP/TCP substrate where compatible |
| `00-engine/baremetal/drivers/net_e1000` | Intel e1000 family driver substrate where hardware matches |
| `00-engine/baremetal/drivers/net_rtl8168h` | Realtek RTL8168H/8111 family substrate where hardware matches |
| `00-engine/baremetal/drivers/usb_xhci` | xHCI substrate if/when local USB input is required |
| `00-engine/baremetal/drivers/nvidia_ga10x` | GA10x/Ampere bare-metal GPU bring-up and channel substrate for the T58 RTX 3060 path |
| `00-engine/baremetal/hal/gpu_ops.inc` | GPU HAL boundary reference/adaptation point |

## Do not inherit as CRN architecture

The following are application-specific rather than platform substrate and are
not CRN core dependencies:

- OpenAI HTTP/Web UI policy and pages;
- Qwen/model-specific loaders and transformer execution policy;
- the upstream global runtime state layout;
- Multiboot compatibility synthesized solely for the existing llm.asm kernel;
- fixed model/context assumptions.

CRN should wrap substrate capabilities behind its own platform/backend boundaries
rather than making Execution/Epoch/Planner/Reservation depend on upstream globals.

## Update rule

Upstream changes are reviewed by commit. Do not silently track `main`. When the
pin moves, record the old/new revision and rerun CRN bare-metal bootstrap and
hardware compatibility tests.

## alpha.3.3 adopted path

The native UEFI smoke loader now operationally adopts the upstream
`02-baremetal-os/uefi_loader.asm` control flow for:

- boot-volume discovery;
- ELF64 validation and two-pass `PT_LOAD` placement;
- CRN entry-header discovery;
- ACPI RSDP lookup;
- final `GetMemoryMap` + stale-key `ExitBootServices` retry.

CRN-specific `BootInfo v1` replaces the upstream model/Multiboot handoff.

## alpha.3.4 adopted hardening substrate

Alpha.3.4 additionally derives from the pinned upstream implementation patterns for:

- `02-baremetal-os/boot.asm`: exception IDT gate construction and normalized error-code stubs;
- `00-engine/baremetal/loader.asm`: dynamic `GetMemoryMap` buffer growth with 16 KiB slack and GOP capture;
- `00-engine/baremetal/discovery.inc`: RSDP signature/20-byte/extended checksum validation.

CRN retains its own BootInfo ABI and serial diagnostics rather than importing the upstream global runtime state.

## alpha.3.7 network reference

Alpha.3.7 separately reviewed `alesha-pro/llm.asm@094b7ad6df33294cef7c4dde42788f6a184f21ab` for networking because the reusable `shared/net` substrate was added after the earlier boot pin. CRN adapts only:

- `shared/net/drivers/virtio_net.asm`: legacy virtqueue setup and polled RX/TX mechanics;
- `shared/net/README.md`: QEMU UDP socket-netdev raw-Ethernet test transport.

The CRN L2 HELLO/WELCOME protocol is CRN-owned. ARP/IPv4/UDP/DHCP are intentionally not duplicated in alpha.3.7; later adoption should wrap the existing upstream stack behind the CRN transport boundary.


## alpha.3.8 routed network adoption

Alpha.3.8 stops deriving protocol logic and instead links two upstream files
unchanged from the primary pin `80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5`:

- `shared/net/netstack.asm` — ARP, IPv4, ICMP and polled UDP;
- `shared/net/dhcp.asm` — DHCPv4 acquire/renew client.

CRN provides only the NIC ABI adapter (`nic_send`, `nic_recv`, `nic_mac`) and a
thin transport adapter that carries the existing CRN1 HELLO/WELCOME payload
over UDP. The upstream source remains in `third_party/llm.asm/upstream` and is
fetched at the pinned revision by `scripts/fetch-llm-asm.sh`; it is not copied
or rewritten into CRN-owned protocol code.


## alpha.3.13 GA10x executor probe

Alpha.3.13 begins the GPU path at the same pinned primary revision
`80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5`, but deliberately adopts only the
**classification boundary** first:

- `00-engine/baremetal/drivers/nvidia_ga10x/pci_ids.inc` — known GA102/GA104/GA106
  device IDs used to decide whether a discovered NVIDIA display function is a
  pinned upstream GA10x candidate;
- `ga10x_probe.inc`, `ga10x_m1.inc`, `ga10x_m2.inc`, `gmmu_v2.asm`,
  `r610_rpc.asm` — recorded as the substrate for the next real-hardware
  milestone, not executed yet.

The CRN-owned alpha.3.13 probe performs no config-space writes, BAR sizing, bus
master enablement, MMIO, firmware upload or GPU DMA. This intentionally avoids
turning a QEMU-only executor-selection regression into an untestable hardware
initialization change.
