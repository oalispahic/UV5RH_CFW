# Build, flash and back up (Linux, also works on macOS)

Everything needed is in this repo:
- `firmware/` is sophiel's CFW at `e52b236`.
- `tools/wrap/` is amoxu's .BF wrap tool.
- `tools/dump_nor.py` and `tools/unbf.py` are our own tools.

See `UPSTREAM.md` for where each piece came from.

**Tested build (in a clean Linux container):** `make` produces `build/bf5rh-fw.bin` at about 57.5 KB (the limit is 60 KB), wraps it into `build/bf5rh-fw.BF`, and confirms it decrypts back byte-for-byte. Nothing has been run against a radio yet.

## 0. One-time setup

```sh
# Debian/Ubuntu
sudo apt install build-essential git python3-venv
curl https://sh.rustup.rs -sSf | sh        # Rust must come from rustup (not the distro / Homebrew package)
source ~/.cargo/env

git clone https://github.com/oalispahic/UV5RH_CFW && cd UV5RH_CFW
python3 -m venv .venv && source .venv/bin/activate
make setup     # thumbv7em target, llvm-tools, cargo-binutils, pyserial/pillow

sudo usermod -aG dialout $USER             # serial access (Arch: uucp); log out and back in
```

On macOS, use `xcode-select --install` instead of apt, and ports look like `/dev/cu.usbserial-*`.

## 1. Build

```sh
make
```

Expected end of the output:

```
app size: 575xx / 61440 bytes
...
bf5rh-fw.BF 1 0xe0a0 0x0 SP 0x20004000 RV 0x80010d5 ...
ROUNDTRIP_OK: .BF decrypts back to the built binary
```

About 11 Rust warnings are normal. **Don't flash unless you see `ROUNDTRIP_OK`.**

## 2. Before flashing

- Find the port: `ls /dev/ttyUSB* /dev/ttyACM*` and `dmesg | tail`.
- `sudo systemctl stop ModemManager`. It probes new serial ports and corrupts transfers.
- Close every other serial program (screen, minicom, your handshake script).
- If you're working over SSH, run everything below inside `tmux`.

## 3. Flash

1. Radio off, with the cable plugged in firmly.
2. **Hold the side key and power on.** You should see a blank LCD with the flashlight on.
3. Run `make flash PORT=/dev/ttyUSB0`.
4. Expected output:
   - `handshake...`
   - `region1 ... declared packages: 57`
   - the chunks being sent
   - `region2: empty, skipping ...`
   - `finished...`
   - `succeed!`

   The flashlight blinks during the transfer, one toggle per frame. **Don't press PTT or any key.**
5. On `succeed!` the radio resets into the new firmware.

**About the region-2 warning:** it's expected. The bootloader accepts END right after region 1, and amoxu flashed a one-region .BF on real hardware. The stock region-2 code stays in place and goes unused.

**If something fails:** the bootloader is never touched, so power off, re-enter flash mode, and run `make flash` again. A timeout at `handshake...` means the wrong port, that you're not in flash mode, or that another program has the port.

## 4. Back up the NOR, right after first boot

Touch nothing on the radio. Wait until its screen is up, then run:

```sh
make dump-cal PORT=/dev/ttyUSB0   # 4 KB calibration block, seconds
make dump-nor PORT=/dev/ttyUSB0   # 2x full 2 MB dump + compare, ~10-30 min total
```

`dump-nor` must end with `DUMPS MATCH`. After that:
1. **Pull the battery.** Don't use the power key, because it writes to the NOR.
2. Copy `dumps/` off the server.

`dumps/*.bin` are git-ignored because they're per-radio data.

If you see `no handshake ACK`, the CFW isn't in its main loop yet. Wait a few seconds and retry.
