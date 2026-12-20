# v0.1-alpha.3.7 — NIC + CRN L2 JOIN

## Goal

Prove that a CRN-owned, post-`ExitBootServices` runtime can drive a NIC with DMA rings, transmit and receive raw Ethernet frames, and complete a bounded CRN node-join exchange without an operating system.

## Reused upstream substrate

Network reference: `alesha-pro/llm.asm@094b7ad6df33294cef7c4dde42788f6a184f21ab` (MIT).

Alpha.3.7 deliberately follows two upstream pieces instead of re-inventing them:

- `shared/net/drivers/virtio_net.asm`: legacy virtio-net queue layout, polled RX/TX descriptor rules and feature negotiation.
- `shared/net/README.md`: QEMU `socket,udp=...,localaddr=...` raw-Ethernet test transport.

The earlier boot/SMP substrate remains pinned to `80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5`.

## Boundary

This milestone is intentionally L2-only:

```text
CRN ELF
  -> virtio-net legacy (QEMU)
  -> Ethernet 0x88B5 HELLO broadcast
  -> host smoke peer
  -> WELCOME(node_id) unicast
  -> NETWORK_READY
```

It does **not** duplicate ARP/IPv4/UDP/DHCP. Those layers already exist upstream and can be adopted after NIC correctness is independently proven.

Network failure is non-terminal: the node still reaches `SELF_READY` because the CRN invariant is that loss of a remote route does not destroy local execution authority.

## CRN L2 smoke frame

EtherType: `0x88B5`.

Payload v1 is 40 bytes:

- magic `CRN1`
- version / type (`HELLO=1`, `WELCOME=2`)
- payload size
- 64-bit nonce
- CPU-count / capability hint
- 64-bit assigned NodeId in WELCOME

The nonce is correlation only, not authentication.

## QEMU acceptance

`test-uefi-network-qemu.sh` runs four CPUs and a forced transitional virtio-net device, starts a host peer first, then asserts:

```text
smp.online=...4 target=...4
nic.virtio=ready
nic.link=up
crn.join.hello=sent nonce=...
crn.join.accepted node=0xC0DEC0DE00000001
NETWORK_READY
SELF_READY
```

The host side must independently report both HELLO and WELCOME.
