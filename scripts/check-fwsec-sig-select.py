#!/usr/bin/env python3

def select(sig_mask: int, sig_count: int, fuse_raw: int):
    ver = 0 if fuse_raw == 0 else fuse_raw.bit_length()
    if ver > 15 or not (sig_mask & (1 << ver)):
        return None
    idx = sum(1 for b in range(ver) if sig_mask & (1 << b))
    if idx >= sig_count:
        return None
    return ver, idx, idx * 384

assert select(0x1, 1, 0) == (0, 0, 0)
assert select(0x7, 3, 0) == (0, 0, 0)
assert select(0x7, 3, 1) == (1, 1, 384)
assert select(0x7, 3, 2) == (2, 2, 768)
assert select(0x7, 3, 3) == (2, 2, 768)
assert select(0x7, 3, 4) is None
print('FWSEC signature-selection model: OK')
