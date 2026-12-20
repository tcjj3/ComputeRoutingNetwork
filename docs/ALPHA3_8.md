# v0.1-alpha.3.8 — Routed IPv4/UDP + DHCP

## Goal

Promote the alpha.3.7 same-L2 JOIN smoke into a routable transport without
writing another IP stack.

## Reused upstream substrate

Pinned llm.asm revision: `80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5`.

Linked unchanged with NASM:

- `shared/net/netstack.asm` — ARP / IPv4 / ICMP / UDP
- `shared/net/dhcp.asm` — DHCPv4

CRN's existing virtio-net driver exports the upstream ABI names
`nic_send`, `nic_recv`, and `nic_mac`.

## Routed smoke topology

```text
CRN guest               deterministic host fixture
10.77.0.2/24             10.77.0.1 gateway/DHCP
    |                              |
    | DHCP DISCOVER/OFFER/REQUEST/ACK
    |<---------------------------->|
    | ARP 10.77.0.1                |
    |<---------------------------->|
    | UDP CRN1 HELLO               | routes logically to
    | dst 198.51.100.77:46000 ---->| 198.51.100.77
    |<-----------------------------| CRN1 WELCOME
```

The peer IP is deliberately outside the guest subnet, so `net_udp_send` must
select the learned gateway and resolve its MAC.

## Build boundary

The normal alpha.3.7 image remains buildable with GNU binutils only. The routed
variant is opt-in with `NET_IP=1` and additionally needs NASM plus the pinned
upstream checkout.

## Graduation

`./scripts/test-uefi-ip-qemu.sh` must observe:

- 4/4 CPUs online;
- L2 bootstrap JOIN;
- DHCP lease;
- gateway ARP reply;
- off-subnet UDP HELLO;
- matching UDP WELCOME;
- `IP_NETWORK_READY`;
- `SELF_READY`.
