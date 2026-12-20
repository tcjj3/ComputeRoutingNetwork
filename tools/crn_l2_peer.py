#!/usr/bin/env python3
"""Minimal CRN L2 peer for alpha.3.7 QEMU smoke testing.

QEMU's UDP socket netdev sends raw Ethernet frames as UDP datagrams, exactly the
technique documented by llm.asm/shared/net/README.md. This peer accepts one CRN
HELLO (EtherType 0x88B5) and returns one unicast WELCOME carrying a stable NodeId.
"""
import argparse
import socket
import struct
import sys

ETHERTYPE = b"\x88\xb5"
MAGIC = b"CRN1"
VERSION = 1
HELLO = 1
WELCOME = 2
PAYLOAD_LEN = 40
FRAME_LEN = 14 + PAYLOAD_LEN
HOST_MAC = bytes.fromhex("0243524e0001")  # 02:43:52:4e:00:01
NODE_ID = 0xC0DEC0DE00000001


def parse_hello(frame: bytes):
    if len(frame) < FRAME_LEN:
        raise ValueError(f"short frame: {len(frame)}")
    if frame[12:14] != ETHERTYPE:
        raise ValueError("wrong ethertype")
    p = frame[14:14 + PAYLOAD_LEN]
    if p[:4] != MAGIC or p[4] != VERSION or p[5] != HELLO:
        raise ValueError("not a CRN HELLO")
    if struct.unpack_from("<H", p, 6)[0] != PAYLOAD_LEN:
        raise ValueError("bad payload length")
    nonce = struct.unpack_from("<Q", p, 8)[0]
    cpus = struct.unpack_from("<I", p, 16)[0]
    caps = struct.unpack_from("<I", p, 20)[0]
    return frame[6:12], nonce, cpus, caps


def build_welcome(dst_mac: bytes, nonce: int) -> bytes:
    payload = bytearray(PAYLOAD_LEN)
    payload[:4] = MAGIC
    payload[4] = VERSION
    payload[5] = WELCOME
    struct.pack_into("<H", payload, 6, PAYLOAD_LEN)
    struct.pack_into("<Q", payload, 8, nonce)
    struct.pack_into("<I", payload, 16, 1)          # peer capacity hint
    struct.pack_into("<I", payload, 20, 0)
    struct.pack_into("<Q", payload, 24, NODE_ID)
    frame = bytearray(dst_mac + HOST_MAC + ETHERTYPE + payload)
    if len(frame) < 60:
        frame.extend(b"\0" * (60 - len(frame)))
    return bytes(frame)


def self_test() -> int:
    guest = bytes.fromhex("525400123456")
    payload = bytearray(PAYLOAD_LEN)
    payload[:4] = MAGIC
    payload[4] = VERSION
    payload[5] = HELLO
    struct.pack_into("<H", payload, 6, PAYLOAD_LEN)
    struct.pack_into("<Q", payload, 8, 0x1122334455667788)
    struct.pack_into("<I", payload, 16, 4)
    struct.pack_into("<I", payload, 20, 7)
    frame = b"\xff" * 6 + guest + ETHERTYPE + payload
    mac, nonce, cpus, caps = parse_hello(frame)
    assert mac == guest and nonce == 0x1122334455667788 and cpus == 4 and caps == 7
    reply = build_welcome(mac, nonce)
    assert reply[:6] == guest and reply[6:12] == HOST_MAC and reply[12:14] == ETHERTYPE
    assert reply[14:18] == MAGIC and reply[19] == WELCOME
    assert struct.unpack_from("<Q", reply, 22)[0] == nonce
    assert struct.unpack_from("<Q", reply, 38)[0] == NODE_ID
    print("crn_l2_peer self-test: OK")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--listen", default="127.0.0.1:17001")
    ap.add_argument("--reply", default="127.0.0.1:17002")
    ap.add_argument("--timeout", type=float, default=8.0)
    ap.add_argument("--self-test", action="store_true")
    args = ap.parse_args()
    if args.self_test:
        return self_test()

    lh, lp = args.listen.rsplit(":", 1)
    rh, rp = args.reply.rsplit(":", 1)
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind((lh, int(lp)))
    sock.settimeout(args.timeout)
    try:
        while True:
            frame, _ = sock.recvfrom(4096)
            try:
                guest_mac, nonce, cpus, caps = parse_hello(frame)
            except ValueError:
                continue
            print(
                "HELLO mac={} nonce=0x{:016X} cpus={} caps=0x{:08X}".format(
                    guest_mac.hex(":"), nonce, cpus, caps
                ),
                flush=True,
            )
            reply = build_welcome(guest_mac, nonce)
            sock.sendto(reply, (rh, int(rp)))
            print(f"WELCOME node=0x{NODE_ID:016X} bytes={len(reply)}", flush=True)
            return 0
    except socket.timeout:
        print("peer timeout: no CRN HELLO", file=sys.stderr)
        return 2
    finally:
        sock.close()


if __name__ == "__main__":
    raise SystemExit(main())
