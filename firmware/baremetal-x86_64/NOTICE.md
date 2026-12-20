# Bare-metal provenance notice

The alpha.3.2–alpha.3.7 x86-64 bootstrap and UEFI loader deliberately derives its boot shape, linker
layout, COM1 initialization and future UEFI handoff strategy from the
MIT-licensed `alesha-pro/llm.asm` project, pinned at:

`80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5`

Relevant upstream files:

- `02-baremetal-os/boot.asm`
- `02-baremetal-os/linker.ld`
- `02-baremetal-os/drivers.asm`
- `02-baremetal-os/uefi_loader.asm`
- `02-baremetal-os/uefi_handoff.inc`
- `00-engine/baremetal/loader.asm`
- `00-engine/baremetal/discovery.inc`

CRN keeps its own protocol/runtime semantics separate from the upstream model
runtime. See `third_party/llm.asm/ADOPTION.md` and `LICENSES/llm.asm-MIT.txt`.

Alpha.3.7 also references the separately reviewed network substrate at
`094b7ad6df33294cef7c4dde42788f6a184f21ab`, specifically
`shared/net/drivers/virtio_net.asm` and `shared/net/README.md`.


Alpha.3.8 links `shared/net/netstack.asm` and `shared/net/dhcp.asm` unchanged
from the primary pinned llm.asm revision. CRN owns only the virtio NIC adapter
and CRN transport payload/handshake semantics.
