#!/usr/bin/env python3
"""Read-only dump of the UV-5RH's 2 MB SPI NOR over the K-cable.

Needs the radio to be running sophiel's bf5rh-fw (not the stock firmware or
the bootloader). It only sends CMD_READ_FLASH_RAW (0x44): 64 bytes per frame,
wire addr = offset / 64. Nothing is written to the radio.

usage: dump_nor.py <path/to/bf-5rh-firmware-open/tools> <port> <out.bin>
          [--start 0xF000] [--len 0x1000]
"""
import argparse, hashlib, sys, time

ap = argparse.ArgumentParser()
ap.add_argument("tools_dir", help="sophiel repo's tools/ dir (for cps_proto.py)")
ap.add_argument("port")
ap.add_argument("out")
ap.add_argument("--start", type=lambda s: int(s, 0), default=0)
ap.add_argument("--len", type=lambda s: int(s, 0), default=0x200000)
a = ap.parse_args()
sys.path.insert(0, a.tools_dir)
from cps_proto import CpsSession, CMD_READ_FLASH_RAW  # noqa: E402

CHUNK = 64
assert a.start % CHUNK == 0 and a.len % CHUNK == 0 and a.start + a.len <= 0x200000
out = bytearray()
t0 = time.monotonic()
with CpsSession(a.port, reboot=False) as s:
    for off in range(a.start, a.start + a.len, CHUNK):
        cmd, addr, data = s.send(CMD_READ_FLASH_RAW, off // CHUNK)
        if cmd != CMD_READ_FLASH_RAW or addr != off // CHUNK or len(data) != CHUNK:
            sys.exit(f"bad reply at 0x{off:06X}: cmd=0x{cmd:02X} addr=0x{addr:04X} len={len(data)}")
        out += data
        if (off // CHUNK) % 256 == 0:
            done = off - a.start + CHUNK
            print(f"\r0x{off:06X}  {100*done//a.len:3d}%  {time.monotonic()-t0:5.0f}s", end="", flush=True)
open(a.out, "wb").write(out)
print(f"\nwrote {len(out)} bytes to {a.out}  sha256={hashlib.sha256(out).hexdigest()}")
