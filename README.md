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
| Calibration backup | ✅ 2026-12-13: `cal_F000.bin` (4 KB) plus two full 2 MB passes with identical hashes (sha256 `685af3a7…6bde986`). PA tables at 0xF000/40/80 and squelch tables at 0xF0C0/D0 look valid. The dumps are kept off-repo |
| CFW flashed | ✅ 2026-12-13: sophiel base (`e52b236`) via `make flash`, and it boots. The single-region .BF path is proven on this radio |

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
2. Run `make`, which builds `firmware/` unmodified, wraps it and checks it.
3. Enter the bootloader (hold the side key at power-on) and run `make flash PORT=/dev/ttyUSB0`.
4. Power on and **touch nothing**: no keys, no PTT.
5. `make dump-cal PORT=…` dumps the 4 KB calibration block.
6. `make dump-nor PORT=…` does two full dumps, which must end in `DUMPS MATCH`.
7. **Pull the battery** rather than using the power key.
8. Copy `dumps/` somewhere off this machine as well.

**Not there yet:** a raw NOR *write* command, which a restore would need. It's the first planned firmware change.

### Recovery
- A bad app image is not a problem: the bootloader at 0x08000000 is never touched by an update. Re-enter flash mode and flash again.
- Back to stock: flash a stock NRF `.BF` (both regions from the same build).
- Lost calibration can only be restored from the dump. That's why the dump comes first.
- Never unprotect or mass erase over SWD. It erases the bootloader too.

## Layout
- `Makefile`: `make setup`, `make`, `make flash PORT=…`, `make dump-cal`, `make dump-nor`.
- `firmware/`: the CFW, a copy of sophiel's bf-5rh-firmware-open at `e52b236` (GPL-3.0). This is where our changes go.
- `tools/wrap/`: amoxu's uv5rm-wrap-tool, which encrypts and wraps a .BF (BSD-3).
- `tools/dump_nor.py`: read-only NOR dump over the cable (needs the CFW running).
- `tools/unbf.py`: decrypts vendor `.BF` files into `*.r1.bin` (app at 0x08001000) and `*.r2.bin` (at 0x1FFFE400).
- `docs/BUILD_AND_FLASH.md`: **start here**.
- `docs/plan.md`: research notes (hardware, .BF format, Ghidra setup, risks).
- `UPSTREAM.md`: provenance and licenses.
- `dumps/`: your NOR dumps (git-ignored).

## References
- https://github.com/sophiel-meow/bf-5rh-firmware-open: Rust CFW base and flasher
- https://github.com/amoxu/Baofeng-UV-5RM-5RH-RE: bootloader dump, .BF format, encryption, factory images
