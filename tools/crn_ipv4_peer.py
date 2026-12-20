#!/usr/bin/env python3
"""Deterministic raw-Ethernet peer for CRN alpha.3.8.

The guest-side ARP/IPv4/UDP/DHCP implementation is the pinned llm.asm
shared/net stack, linked unchanged.  This host-only test fixture intentionally
acts as a tiny DHCP server + one-hop gateway so the smoke test proves an
off-subnet CRN UDP HELLO really traverses the guest's gateway path.
"""
import argparse
import socket
import struct
import sys
import time

ETH_ARP = 0x0806
ETH_IP = 0x0800
ETH_CRN = 0x88B5
CRN_MAGIC = b"CRN1"
CRN_VERSION = 1
CRN_HELLO = 1
CRN_WELCOME = 2
CRN_LEN = 40
NODE_ID = 0xC0DEC0DE00000001

SERVER_MAC = bytes.fromhex("0243524e0002")
SERVER_IP = bytes([10, 77, 0, 1])
GUEST_IP = bytes([10, 77, 0, 2])
MASK = bytes([255, 255, 255, 0])
REMOTE_IP = bytes([198, 51, 100, 77])
BCAST_IP = bytes([255, 255, 255, 255])
UDP_PEER_PORT = 46000
UDP_GUEST_PORT = 46001


def csum(data: bytes) -> int:
    if len(data) & 1:
        data += b"\0"
    total = sum(struct.unpack("!%dH" % (len(data) // 2), data))
    while total >> 16:
        total = (total & 0xFFFF) + (total >> 16)
    return (~total) & 0xFFFF


def pad_eth(frame: bytes) -> bytes:
    return frame if len(frame) >= 60 else frame + b"\0" * (60 - len(frame))


def eth(dst: bytes, src: bytes, etype: int, payload: bytes) -> bytes:
    return pad_eth(dst + src + struct.pack("!H", etype) + payload)


def ipv4_udp(src_ip: bytes, dst_ip: bytes, sport: int, dport: int, payload: bytes) -> bytes:
    udp = struct.pack("!HHHH", sport, dport, 8 + len(payload), 0) + payload
    total = 20 + len(udp)
    ip = bytearray(struct.pack(
        "!BBHHHBBH4s4s", 0x45, 0, total, 0x3137, 0x4000, 64, 17, 0, src_ip, dst_ip
    ))
    struct.pack_into("!H", ip, 10, csum(bytes(ip)))
    return bytes(ip) + udp


def parse_crn(payload: bytes, want_type: int):
    if len(payload) < CRN_LEN or payload[:4] != CRN_MAGIC:
        return None
    if payload[4] != CRN_VERSION or payload[5] != want_type:
        return None
    if struct.unpack_from("<H", payload, 6)[0] != CRN_LEN:
        return None
    return (
        struct.unpack_from("<Q", payload, 8)[0],
        struct.unpack_from("<I", payload, 16)[0],
        struct.unpack_from("<I", payload, 20)[0],
    )


def crn_welcome(nonce: int) -> bytes:
    p = bytearray(CRN_LEN)
    p[:4] = CRN_MAGIC
    p[4] = CRN_VERSION
    p[5] = CRN_WELCOME
    struct.pack_into("<H", p, 6, CRN_LEN)
    struct.pack_into("<Q", p, 8, nonce)
    struct.pack_into("<I", p, 16, 1)
    struct.pack_into("<I", p, 20, 0)
    struct.pack_into("<Q", p, 24, NODE_ID)
    return bytes(p)


def dhcp_type(payload: bytes):
    if len(payload) < 240 or payload[236:240] != b"\x63\x82\x53\x63":
        return None
    i = 240
    while i < len(payload):
        code = payload[i]
        if code == 0:
            i += 1
            continue
        if code == 255:
            break
        if i + 1 >= len(payload):
            break
        n = payload[i + 1]
        if i + 2 + n > len(payload):
            break
        if code == 53 and n >= 1:
            return payload[i + 2]
        i += 2 + n
    return None


def build_dhcp_reply(req: bytes, guest_mac: bytes, msg_type: int) -> bytes:
    p = bytearray(300)
    p[0:4] = bytes([2, 1, 6, 0])
    p[4:8] = req[4:8]                 # xid
    p[16:20] = GUEST_IP               # yiaddr
    p[20:24] = SERVER_IP              # siaddr
    p[28:34] = guest_mac
    p[236:240] = b"\x63\x82\x53\x63"
    opts = bytearray()
    opts += bytes([53, 1, msg_type])
    opts += bytes([1, 4]) + MASK
    opts += bytes([3, 4]) + SERVER_IP
    opts += bytes([54, 4]) + SERVER_IP
    opts += bytes([51, 4]) + struct.pack("!I", 3600)
    opts += bytes([255])
    p[240:240 + len(opts)] = opts
    return eth(b"\xff" * 6, SERVER_MAC, ETH_IP,
               ipv4_udp(SERVER_IP, BCAST_IP, 67, 68, bytes(p)))


def build_arp_reply(guest_mac: bytes) -> bytes:
    arp = struct.pack("!HHBBH", 1, ETH_IP, 6, 4, 2)
    arp += SERVER_MAC + SERVER_IP + guest_mac + GUEST_IP
    return eth(guest_mac, SERVER_MAC, ETH_ARP, arp)


def parse_ipv4_udp(frame: bytes):
    if len(frame) < 14 + 20 + 8 or struct.unpack_from("!H", frame, 12)[0] != ETH_IP:
        return None
    ip = frame[14:]
    if ip[0] >> 4 != 4:
        return None
    ihl = (ip[0] & 0x0F) * 4
    if ihl < 20 or len(ip) < ihl + 8 or ip[9] != 17:
        return None
    total = struct.unpack_from("!H", ip, 2)[0]
    if total > len(ip) or total < ihl + 8:
        return None
    udp = ip[ihl:total]
    sport, dport, ulen, _ = struct.unpack_from("!HHHH", udp, 0)
    if ulen < 8 or ulen > len(udp):
        return None
    return ip[12:16], ip[16:20], sport, dport, udp[8:ulen]


def self_test() -> int:
    guest = bytes.fromhex("525400123456")
    hello = bytearray(CRN_LEN)
    hello[:4] = CRN_MAGIC
    hello[4] = 1
    hello[5] = CRN_HELLO
    struct.pack_into("<H", hello, 6, CRN_LEN)
    struct.pack_into("<Q", hello, 8, 0x1122334455667788)
    struct.pack_into("<I", hello, 16, 4)
    struct.pack_into("<I", hello, 20, 7)
    assert parse_crn(bytes(hello), CRN_HELLO) == (0x1122334455667788, 4, 7)
    assert struct.unpack_from("<Q", crn_welcome(0x1122334455667788), 24)[0] == NODE_ID

    req = bytearray(300)
    req[0:4] = bytes([1, 1, 6, 0])
    req[4:8] = b"\x11\x22\x33\x44"
    req[28:34] = guest
    req[236:240] = b"\x63\x82\x53\x63"
    req[240:244] = bytes([53, 1, 1, 255])
    offer = build_dhcp_reply(bytes(req), guest, 2)
    parsed = parse_ipv4_udp(offer)
    assert parsed and parsed[2:4] == (67, 68)
    assert parsed[4][16:20] == GUEST_IP

    arp = build_arp_reply(guest)
    assert arp[12:14] == b"\x08\x06" and arp[22:28] == SERVER_MAC
    print("crn_ipv4_peer self-test: OK")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--listen", default="127.0.0.1:17101")
    ap.add_argument("--reply", default="127.0.0.1:17102")
    ap.add_argument("--timeout", type=float, default=12.0)
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        return self_test()

    lh, lp = args.listen.rsplit(":", 1)
    rh, rp = args.reply.rsplit(":", 1)
    reply_addr = (rh, int(rp))
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind((lh, int(lp)))
    sock.settimeout(0.5)
    deadline = time.monotonic() + args.timeout
    guest_mac = None
    l2_ok = False
    offered = False
    acked = False

    try:
        while time.monotonic() < deadline:
            try:
                frame, _ = sock.recvfrom(4096)
            except socket.timeout:
                continue
            if len(frame) < 14:
                continue
            dst, src = frame[:6], frame[6:12]
            etype = struct.unpack_from("!H", frame, 12)[0]

            if etype == ETH_CRN:
                v = parse_crn(frame[14:], CRN_HELLO)
                if not v:
                    continue
                nonce, cpus, caps = v
                guest_mac = src
                print(f"L2_HELLO mac={src.hex(':')} nonce=0x{nonce:016X} cpus={cpus} caps=0x{caps:08X}", flush=True)
                sock.sendto(eth(src, SERVER_MAC, ETH_CRN, crn_welcome(nonce)), reply_addr)
                print(f"L2_WELCOME node=0x{NODE_ID:016X}", flush=True)
                l2_ok = True
                continue

            if etype == ETH_ARP and guest_mac and len(frame) >= 42:
                op = struct.unpack_from("!H", frame, 20)[0]
                target = frame[38:42]
                if op == 1 and target == SERVER_IP:
                    sock.sendto(build_arp_reply(guest_mac), reply_addr)
                    print("ARP_REPLY gateway=10.77.0.1", flush=True)
                continue

            parsed = parse_ipv4_udp(frame)
            if not parsed:
                continue
            src_ip, dst_ip, sport, dport, payload = parsed

            if sport == 68 and dport == 67 and len(payload) >= 240:
                mt = dhcp_type(payload)
                guest_mac = payload[28:34]
                if mt == 1:
                    sock.sendto(build_dhcp_reply(payload, guest_mac, 2), reply_addr)
                    offered = True
                    print("DHCP_OFFER ip=10.77.0.2 gw=10.77.0.1", flush=True)
                elif mt == 3:
                    sock.sendto(build_dhcp_reply(payload, guest_mac, 5), reply_addr)
                    acked = True
                    print("DHCP_ACK ip=10.77.0.2", flush=True)
                continue

            if (dst_ip == REMOTE_IP and sport == UDP_GUEST_PORT and dport == UDP_PEER_PORT):
                v = parse_crn(payload, CRN_HELLO)
                if not v or not guest_mac:
                    continue
                nonce, cpus, caps = v
                print(f"UDP_HELLO dst=198.51.100.77 nonce=0x{nonce:016X} cpus={cpus} caps=0x{caps:08X}", flush=True)
                reply = eth(
                    guest_mac,
                    SERVER_MAC,
                    ETH_IP,
                    ipv4_udp(REMOTE_IP, GUEST_IP, UDP_PEER_PORT, UDP_GUEST_PORT, crn_welcome(nonce)),
                )
                sock.sendto(reply, reply_addr)
                print(f"UDP_WELCOME node=0x{NODE_ID:016X}", flush=True)
                if l2_ok and offered and acked:
                    return 0
        print("peer timeout before routed CRN join completed", file=sys.stderr)
        return 2
    finally:
        sock.close()


if __name__ == "__main__":
    raise SystemExit(main())
