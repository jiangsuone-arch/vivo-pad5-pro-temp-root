#!/usr/bin/env python3
"""Replace the kernelsu.ko embedded in the gate loader (exploit-vivo).

Usage: build_loader.py <loader.base> <new_kernelsu.ko> <out exploit-vivo301>

Source format: NanalyCollins/cve-2026-143466-sukisu-nova scripts/repack_loader.py
Layout: 4 assets + trailing table [name[16], size(u32 LE), offset(u32 LE)] x N,
then count(u32), 'MOON', 'SYX1'.
"""
import struct
import sys


def main():
    if len(sys.argv) != 4:
        raise SystemExit("usage: build_loader.py loader.base new_kernelsu.ko out")
    base, newko, out = sys.argv[1:4]
    ex = open(base, "rb").read()
    ko = open(newko, "rb").read()
    engine_off, engine_sz = 854880, 63920
    x200_off, x200_sz = 1489384, 438352
    probe_off, probe_sz = 1927736, 60856
    ko_off = 918800
    prefix = ex[:ko_off]
    x200 = ex[x200_off:x200_off + x200_sz]
    probe = ex[probe_off:probe_off + probe_sz]
    x200_new = ko_off + len(ko)
    probe_new = x200_new + x200_sz

    def ent(name, size, off):
        b = name.encode()
        b += b"\0" * (16 - len(b))
        return b + struct.pack("<II", size, off)

    table = (
        ent("xauto_engine", engine_sz, engine_off)
        + ent("xauto_mgr.ko", len(ko), ko_off)
        + ent("x200_bind", x200_sz, x200_new)
        + ent("xauto_probe", probe_sz, probe_new)
        + struct.pack("<I", 4)
        + struct.pack("<I", 0x4D4F4F4E)
        + struct.pack("<I", 0x53595831)
    )
    data = prefix + ko + x200 + probe + table
    open(out, "wb").write(data)
    print("wrote", out, len(data), "ko", len(ko))


if __name__ == "__main__":
    main()
