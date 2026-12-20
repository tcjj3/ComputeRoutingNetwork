#!/usr/bin/env python3
"""Independent alpha.3.19 WPR2/FRTS layout oracle for pinned R610 inputs."""

def align_down(x, a): return x & ~(a - 1)
def align_up(x, a): return (x + a - 1) & ~(a - 1)

def heap_size(fb):
    gib = (fb + (1<<30) - 1) >> 30
    return (22+8+96)*1024*1024 + align_up(gib * 96*1024, 1<<20)

def layout(fb, vga=0, boot=24576, image=84226048, nonwpr=1<<20):
    vga_workspace = fb - 0x100000
    if vga:
        vga_workspace = vga if vga >= vga_workspace else fb - 0x20000
    end = align_down(vga_workspace, 0x20000)
    frts = end - 0x100000
    boot_off = align_down(frts - boot, 4096)
    fw_off = align_down(boot_off - image, 65536)
    heap = heap_size(fb)
    heap_off = align_down(fw_off - heap, 1<<20)
    rsvd = heap_off - (1<<20)
    start = rsvd - align_up(nonwpr, 1<<20)
    return vga_workspace, end, frts, boot_off, fw_off, heap_off, rsvd, start, heap

vals = layout(0x1800 << 20)
expected = (0x17ff00000,0x17ff00000,0x17fe00000,0x17fdfa000,0x17ada0000,0x172e00000,0x172d00000,0x172c00000,0x07f00000)
assert vals == expected, (tuple(hex(x) for x in vals), tuple(hex(x) for x in expected))
print('alpha.3.19 pinned R610 6GiB layout oracle: OK')
print(' '.join(f'{x:#x}' for x in vals))
