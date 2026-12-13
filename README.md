# UV5RH_CFW

Custom firmware for the Baofeng UV-5RH (NRF variant). The goal is a better UI, language and customization than stock, reusing the existing RF drivers.

## Status (2026-12-13)

| Item | State |
|---|---|
| Radio | UV-5RH, stock fw **5RHNRF V0.22 Factory** |
| MCU | Artery AT32F421C8T7 (silk `SYN2A-000`), 64 KB flash, 16 KB SRAM. Not yet visually confirmed |
| RF | FD6818B (BK4829-class, chip ID `0x4829`), inferred from "NRF" in the version string. Not yet confirmed |
| SPI NOR | XMC 25QH16C, 2 MB. Holds channels, settings, logo and **per-radio calibration at 0xF000–0xF2xx** |
| Bootloader comms | ✅ Handshake works: 115200 8N1, `CMD_HANDSHAKE "BOOTLOADER"` returns `AA 01 06 00 00 C4 14 EF` (confirmed twice) |
| Stock app dump | ❌ Not possible from the radio: the bootloader has no read command and Flash Access Protection is on. Use a vendor `.BF` and decrypt it with `tools/unbf.py` (public NRF builds go up to V0.14) |
| Calibration backup | ⏳ Next step. See "Safe order" below |
| CFW flashed | ❌ Not yet |

### Bench observations, explained
- **Flashlight toggles on every bootloader frame.** The bootloader XORs PF7 (GPIOF->ODT bit 7) for each received frame, so it acts as an activity LED. This is normal.
- **`AA 00 E1 00 00 97 01 EF` on PTT.** PTT shares the K-connector serial line, so pressing it sends noise and the bootloader rejects it as a bad frame with error E1. This is harmless. Don't press PTT while flashing.

## Safe order: flash the base CFW and back up the NOR

The base is [sophiel-meow/bf-5rh-firmware-open](https://github.com/sophiel-meow/bf-5rh-firmware-open), which targets AT32F421 + FD6818B.
I checked its source (commit 2026-09-06):
- Boot only **reads** the NOR.
- The calibration sector 0xF000 is **never written** by any code path.
- It writes 0x8000, 0x9000 and 0xE000 only on VFO/settings changes, on power-off with the power key, or on factory reset.
- Flashing the MCU never touches the NOR.

1. Optional: read your channels with the stock CPS or CHIRP while the radio is still stock.
2. Build sophiel's firmware **unmodified**, then wrap it with amoxu's `uv5rm-wrap-tool -m wrap`.
3. Enter the bootloader (hold the side key at power-on) and run `tools/flash.py <fw.BF> <port>` from sophiel's repo.
4. Power on and **touch nothing**: no keys, no PTT.
5. Dump the calibration block first:
   `python3 tools/dump_nor.py <sophiel>/tools <port> dumps/cal_F000.bin --start 0xF000 --len 0x1000`
6. Do two full dumps:
   `python3 tools/dump_nor.py <sophiel>/tools <port> dumps/nor_a.bin`
   `python3 tools/dump_nor.py <sophiel>/tools <port> dumps/nor_b.bin`
   The sha256 hashes **must match**. Expect about 5–15 minutes per pass.
7. **Pull the battery** rather than using the power key.
8. Copy `dumps/` somewhere off this machine as well.

**Not there yet:** a raw NOR *write* command, which a restore would need. It's the first planned firmware change.

### Recovery
- A bad app image is not a problem: the bootloader at 0x08000000 is never touched by an update. Re-enter flash mode and flash again.
- Back to stock: flash a stock NRF `.BF` (both regions from the same build).
- Lost calibration can only be restored from the dump. That's why the dump comes first.
- Never unprotect or mass erase over SWD. It erases the bootloader too.

## Layout
- `docs/BUILD_AND_FLASH.md`: step-by-step build, wrap, flash and dump guide (Linux and macOS).
- `docs/plan.md`: full research notes (hardware, .BF format, Ghidra setup, Cardputer wiring, risks).
- `tools/dump_nor.py`: read-only NOR dump over the cable (needs the CFW running).
- `tools/unbf.py`: decrypt vendor `.BF` files into `*.r1.bin` (app @0x08001000) and `*.r2.bin` (@0x1FFFE400).
- `dumps/`: your NOR dumps. Git-ignored by default, because they're per-radio data.

## References
- https://github.com/sophiel-meow/bf-5rh-firmware-open: Rust CFW base and flasher
- https://github.com/amoxu/Baofeng-UV-5RM-5RH-RE: bootloader dump, .BF format, encryption, factory images
