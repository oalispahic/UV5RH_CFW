# UV-5RH (5RHNRF V0.22): dump, RE and custom firmware plan

Research only. Nothing below has been run against the radio.

## 1. What's in the radio

| Part | What | Source |
|---|---|---|
| MCU | Artery **AT32F421C8T7** (Cortex-M4, 120 MHz, 64 KB flash, 16 KB SRAM). It's relabelled **SYN2A-000**, and Artery's ISP bootloader has been replaced | amoxu RE repo |
| RF | **FD6818B**, a BK4829-class chip (chip ID 0x4829). The "NRF" in `5RHNRF` refers to this variant. Other variants use the BK4819 ("BK" label, 0x4819) or the AT1846S (the "L" edition) | sophiel `src/drivers/fd6818b.rs`, `ui/boot.rs`; stock strings `%sNRF` |
| SPI NOR | XMC **25QH16C**, 16 Mbit (2 MB). It holds channels, settings, the boot logo, voice prompts **and per-radio calibration** (PA tables, squelch, battery, band limits at 0xF000–0xF2xx) | sophiel `flash_map.rs` |
| FM | RDA5807 | sophiel drivers |
| LCD | ST7735 TFT | sophiel drivers |

**How to confirm on your board (in order of risk):**
1. Pull the battery and look for the round sticker: "BK" means BK4819, and NRF/FD units usually have something else. Your firmware string already says NRF, so this is a sanity check only.
2. Open the radio (back screws, then lift the board) and read the chip markings: `SYN2A-000` for the MCU, `FD6818`/`BK4829` for the RF chip, `25QH16` for the flash. Compare against amoxu `teardown/10-pcb-top.jpg` and `11-pcb-bottom.jpg`.
3. With an SWD probe, read `DBGMCU_IDCODE` at 0xE0042000 and the flash size register at 0x1FFFF7E0. Both are readable even with read protection on, and they confirm an AT32F421x8.
4. Once a firmware you control is running, read RF register 0x00. The sophiel firmware prints it on the debug UART (`fd6818 chip id = 0x4829`).

## 2. Can you dump the stock firmware? Not over the cable.

- **The bootloader has no read command.** The dumped bootloader (`dumped_btldr.bin`) only dispatches 0x01 handshake, 0x03 update, 0x04/0x05 data, and 0x45 end. Everything else returns 0xE5.
- **SWD won't read it either.** Flash Access Protection (FAP) is enabled, so a debugger can't read flash. Turning FAP off triggers a **mass erase**.
- **Flashing a dumper app erases the stock app.** That's how amoxu dumped the 4 KB bootloader: a tiny app that sends it out over UART. That works for the bootloader, but loading that app wipes the 60 KB stock app.
- **So your V0.22 image can only come from a vendor .BF file.** The update encryption is broken: a XOR with "KDHT"/"RBGI" on rotating 1 KB packages, with bytes 0x00/0xFF/key/~key skipped and the first 2 and last 2 packages left in plaintext. `tools/unbf.py` decrypts the files cleanly; all 7 in amoxu's `factory_firmware` give SP=0x20003Dxx and Reset=0x080010E1. Public NRF images only go up to **V0.14**. Ask your seller or Baofeng for the V0.22 .BF, or work from V0.14, which is very likely close.
- **Things you *can* dump without risk:**
  1. The **SPI NOR**, with a SOIC-8 clip and a CH341A (1.8/3.3 V, radio unpowered). Do this before anything else, because it holds your calibration.
  2. Channels and settings, with the stock CPS or CHIRP if it supports the 5RH.

## 3. The two .BF regions

Header (big-endian): `u8 count, u32 len1, u32 len2, 7 bytes unused`, followed by the regions from offset 0x10.

- **Region 1** is the app, encrypted. It is written to **0x08001000–0x0800FFFF** (60 KB; stock NRF uses about 59 KB). Bootloader occupies 0x08000000–0x08000FFF and is never touched.
- **Region 2** is about 1.3 KB of **plaintext Thumb code and strings**, written to **0x1FFFE400** (the AT32 "system memory" area, repurposed as extra flash; this is why Artery ISP is gone). The stock app calls into it (17 pointers to 0x1FFFE4xx–0x1FFFE8xx) and it jumps back into the app through `movw/movt r12; bx r12` veneers. Strings include `BOTH`, `VOLTAGE`, `LOGO`, `MEMCH`. **Region 1 and region 2 must come from the same build.** A custom image that leaves region 2 out keeps the old stock region 2, which is harmless as long as your code never calls it.

Your bench observations, explained:
- **Flashlight toggles on every frame.** The bootloader XORs bit 7 of GPIOF->ODT (0x48001414) for each received command, so PF7 is the flashlight and it doubles as an activity LED. This is normal.
- **`AA 00 E1 …` on PTT.** PTT shares the K-connector serial line, so pressing it sends noise. The bootloader parses that as a bad frame and answers with error E1. This is harmless; just don't press PTT while flashing.

## 4. Ghidra setup

- **Language:** ARM Cortex, little-endian, Thumb (`ARM:LE:32:Cortex`).
- **Memory map:**
  - `0x08000000` bootloader (`dumped_btldr.bin`, 4 KB, R-X)
  - `0x08001000` app (decrypted region 1, R-X)
  - `0x1FFFE400` region 2 (R-X)
  - `0x20000000` SRAM, 16 KB (RW, uninitialised)
  - `0x40000000–0x400FFFFF` and `0x48000000–0x48001FFF` peripherals (volatile; GPIO lives at 0x48000000)
  - `0xE0000000` Cortex-M SCS
- **SVD:** use `AT32F421xx_v2.svd` from ArteryTek's pack (`ArteryTek.AT32F421_DFP`, or their GitHub `AT32F421_Firmware_Library`) and load it with the **SVD-Loader** Ghidra script (leveldown-security). sophiel's `at32f421-pac` crate is generated from the same SVD.
- **Vector table:** apply it at 0x08001000 (SP, then Reset at 0x080010E1). Create functions from every vector entry, then run auto-analysis.
- **Fast way in:** diff against the vendor SDK lineage that sophiel cites (`DevFD6818.c`, the stock `nrf014.dis` PA table at 0x0800E0E0), and trace the bit-banged 3-wire bus on PA3 (SDIO), the PA SCK line and PC SCN to find `Rfic_WriteReg`/`ReadReg`. From there, the RF register init sequence is the most valuable thing to extract.

## 5. Path to custom firmware

Build on **sophiel bf-5rh-firmware-open**. It's Rust, it already targets **AT32F421 + FD6818B**, it lays out flash exactly like stock (app at 0x08001000, 60 KB), it reuses the stock NOR flash layout and calibration addresses, and it has drivers for the RF chip, ST7735, RDA5807, keypad and NOR flash, plus an app loader for overlay apps in NOR. It is marked experimental, and its flasher warns that the empty region-2 path is unverified on real hardware.

Suggested order:
1. Dump the NOR (CH341A) and keep two copies.
2. Get an SWD probe working and confirm the IDs (section 1.3). Do not unprotect.
3. Build sophiel's firmware unmodified. Wrap it with `uv5rm-wrap-tool -m wrap` and flash it. Check the chip ID log, RX, and **low-power TX into a dummy load**, and compare the power to stock.
4. Fork it and replace the UI, language and menus first. Keep `drivers/fd6818b.rs` and the calibration reads as they are.
5. Rebuild features from there, using stock RE (section 4) only where its behaviour or tables are better.

## 6. Recovery and brick risk

| Failure | Recovery |
|---|---|
| Custom app crashes or hangs | Bootloader is untouched. Hold the side key at power-on and re-flash any .BF. **Low risk.** |
| Want stock back | Flash a decrypted-matching stock .BF (both regions). V0.22 is only possible if you get that file; V0.13/0.14 NRF are available. |
| Calibration in NOR overwritten | Restore from the CH341A dump. Without a dump, TX power and squelch are wrong **permanently** unless you re-calibrate. |
| Bootloader damaged (only from SWD mass erase/unprotect) | SWD: write `dumped_btldr.bin` to 0x08000000 and region 2 to 0x1FFFE400 (and the matching user system data), then app. This is possible, but note that the public bootloader dump came from a BK unit. **Don't unprotect unless you have to.** |
| Power loss mid-flash | Bootloader survives, so just retry. |

Never transmit with no antenna or load, and keep TX tests short and low-power until the PA tables are verified.

## 7. Hardware shopping list
- SOIC-8 test clip and CH341A programmer (no 1.8 V adapter needed: the 25QH16C runs at 3.3 V). Use `flashrom` to dump it. In-circuit reads can back-power the MCU. If reads are flaky, hold the MCU in reset (NRST to GND) or lift the chip.
- SWD probe: ST-Link V2 clone, J-Link, or a Pi Pico running debugprobe, with OpenOCD (Artery's OpenOCD fork supports AT32) or pyOCD with the Artery pack. Find the SWDIO/SWCLK pads (PA13/PA14) using the teardown photos and a multimeter.
- A USB-UART adapter for the K-connector debug serial (you already have the cable).
- A 50 Ω dummy load and an SDR (RTL-SDR) or power meter for TX checks.
- Fine soldering iron and Kapton tape for the SWD wires.

## 8. Using the Cardputer Zero instead of a CH341A or SWD probe

The CardputerZero is a Raspberry Pi CM0 with 3.3 V GPIO. Its EXT 14-pin header exposes the following (per M5Stack docs):

- SPI0: G11 SCLK (pin 7), G10 MOSI (pin 9), G9 MISO (pin 11), G7 CE1 (pin 13)
- Free GPIO: G22 (pin 5), G26 (pin 1), G23 (pin 3)
- Ground on pin 4

There is **no 3.3 V pin on the header**, only 5 V. SPI0 MOSI and SCLK are shared with the built-in display (display chip select is G8/CE0).

### A. SPI NOR dump (do this first)

25QH16C SOIC-8 pinout: 1 CS, 2 DO, 3 WP, 4 GND, 5 DI, 6 CLK, 7 HOLD, 8 VCC.

| Flash pin | Cardputer |
|---|---|
| 1 CS | G7 / CE1 (pin 13) |
| 2 DO | G9 / MISO (pin 11) |
| 5 DI | G10 / MOSI (pin 9) |
| 6 CLK | G11 / SCLK (pin 7) |
| 4 GND | GND (pin 4) |
| 3 WP, 7 HOLD | leave them; the board already pulls them to VCC (check with a meter) |

**Power** (choose one; the radio must be **off**):
1. **Recommended:** power the board from its **own battery**, and **hold the MCU in reset** by tying NRST (LQFP48 pin 7) to GND. The flash then gets its normal 3.3 V and the AT32 leaves its SPI pins tri-stated. GND must be shared with the Cardputer.
2. Feed 3.3 V into flash pin 8 from an LDO (AMS1117-3.3 from 5VOUT). This also back-powers the rest of the 3.3 V rail, including the MCU, which may then drive the bus. Still hold NRST low.

Never feed 5 V into anything.

**Software:**
- Enable `dtparam=spi=on` (or a `spi0-1cs`/`spi0-2cs` overlay so `/dev/spidev0.1` exists alongside the display).
- Read it:
  `flashrom -p linux_spi:dev=/dev/spidev0.1,spispeed=1000 -r nor1.bin`
- Read again into `nor2.bin` and `nor3.bin`, and check that all three are identical (`sha256sum`). Only trust a dump that matches across reads.
- If the shared display bus fights you, use bit-banging on the free pins instead:
  `flashrom -p linux_gpio_spi:gpiochip=0,cs=22,sck=26,mosi=23,miso=<free pin>` (needs flashrom 1.4+). You will need to free G2, G3, G14 or G15 as the 4th line.
- If flashrom doesn't recognise the XMC part by name, it can still read it through SFDP. Expected JEDEC ID: 0x20 0x40 0x15.

**No clip?** Solder 30–32 AWG wire directly to the SOIC legs. This is also how you'd attach SWD.

### B. SWD (optional insurance, read-only to begin with)

- AT32F421C8T7 LQFP48, same footprint as STM32F1 LQFP48. **Check this against Artery's datasheet:** PA13/SWDIO is pin 34, PA14/SWCLK pin 37, NRST pin 7, BOOT0 pin 44. Find test pads with continuity checks against the teardown photos.
- Wiring: SWCLK to G22, SWDIO to G26, NRST to G23, GND to GND. The target is powered by its own battery. Don't connect 3.3 V between the boards.
- OpenOCD config, using the `linuxgpiod` adapter:
  ```
  adapter driver linuxgpiod
  adapter gpio swclk 22 -chip 0
  adapter gpio swdio 26 -chip 0
  adapter gpio srst 23 -chip 0
  transport select swd
  adapter speed 200
  swd newdap at32 cpu -expected-id 0x2ba01477
  dap create at32.dap -chip at32.cpu
  target create at32.cpu cortex_m -dap at32.dap
  reset_config srst_only
  init
  mdw 0xE0042000   ;# DBGMCU IDCODE
  mdw 0x1FFFF7E0   ;# flash size
  ```
- **Never** run an unprotect, mass erase or option-byte write. For recovery writes you'd later need Artery's OpenOCD fork (`ArteryTek/openocd`), which includes the AT32 flash driver.

### C. No-hardware fallback

sophiel's firmware has a CPS command, `CMD_READ_FLASH_RAW` (0x44, `tools/cps_proto.py`), that reads the NOR over the normal cable. On first boot it only erases the DTMF (0xA000), FM (0xC000) and first-boot-marker (0xB000) sectors. It leaves calibration (0xF000) and channels alone. So you *could* flash it and then dump the NOR over the cable. The catch is that the first write has already happened before you have a backup. Option A removes that risk.

### Cheap upgrades worth having
- A Pi Pico running `debugprobe` (about $4): a proper SWD probe and USB-UART in one.
- A SOIC-8 clip (about $3).

## 9. Software-only path: flash the CFW first, then dump the NOR over the cable

I checked this against sophiel's source (commit from 2026-09-06).

**What the firmware writes to the NOR:**
- **On boot: nothing.** Boot only reads calibration (0xF000+), settings, VFO and the logo. `first_boot_format()` exists but nothing calls it.
- **Calibration sector 0xF000–0xFFFF: never written** by any code path. Overlay apps are blocked below 0x14C000.
- Writes do happen in these cases:
  - VFO changes, which write the wear-leveled 0x8000 sector
  - settings changes (0x9000)
  - **power-off with the power key** (`save_channel_state`, 0xE000)
  - factory reset (0x8000, 0x9000, 0xE000, 0xC000)
  - CPS writes (channels, logo, apps)

  The first save into a sector holding stock-format data erases that sector.
- **Flashing the MCU never touches the NOR.** It's a separate chip.

**The dump command already exists:** `CMD_READ_FLASH_RAW` (0x44) in `src/cps/mod.rs`. It reads 64 bytes per frame, addressed as offset/64, and covers the full 2 MB. There was no host tool for it, so I wrote `tools/dump_nor.py`, which uses sophiel's `cps_proto.py` and only sends reads. Expect roughly 5–15 minutes for a full pass at 115200.

**Safe order:**
1. Optional: read your channels with the stock CPS or CHIRP while the radio is still stock.
2. Flash sophiel's firmware unmodified through the bootloader.
3. Power on and **don't touch anything**: no keys, no PTT, no VFO or menu changes.
4. Run `dump_nor.py ... nor_a.bin`, then a second pass into `nor_b.bin`, and compare the sha256 hashes. Also do a quick `--start 0xF000 --len 0x1000` read of the calibration block first, so the most valuable 4 KB is safe within seconds.
5. **Pull the battery** rather than using the power key, if you want the 0xE000 stock data untouched. Once you have matching dumps, this no longer matters.
6. Keep the dumps in 2+ places. After that you can use and modify the firmware freely.

**Still missing: a way to *restore* the NOR.** CPS only writes to channels, logo, overlay apps and the satellite table. Restoring calibration or stock settings would need a raw-write command (for example 0x64) added to the firmware. That's a small code change, and best kept behind a guard so 0xF000 can't be overwritten by accident.
