# Build and flash the base CFW (Linux and macOS)

Base: [sophiel-meow/bf-5rh-firmware-open](https://github.com/sophiel-meow/bf-5rh-firmware-open), pinned to commit **`e52b236`** ("spectrum app"). I build-tested that commit on Linux:
- The build gives `bf5rh-fw.bin` = **57,492 bytes**. The limit is 61,440 (60 KB).
- After wrapping, `bf5rh-fw.BF` = 57,508 bytes, with region count 1 and no region 2.
- The wrapped file decrypts back byte-for-byte with `tools/unbf.py`.

Nothing has been run against a radio yet.

## Linux differences (read first if you're on Linux)
- Compiler for the wrap tool: `sudo apt install build-essential git python3-venv` (or your distro's equivalent) instead of `xcode-select`.
- Serial port: `/dev/ttyUSB0` (CH340/CP210x/PL2303 cables) instead of `/dev/cu.*`. Check with `ls /dev/ttyUSB* /dev/ttyACM*` and `dmesg | tail`.
- Permissions: `sudo usermod -aG dialout $USER` (on Arch: `uucp`), then log out and back in.
- **ModemManager** can grab new serial ports and send AT probes, which corrupts the session. Stop it while flashing: `sudo systemctl stop ModemManager`.
- Hashes: `sha256sum` instead of `shasum -a 256`.
- Paths: replace `~/Documents/projekti` below with wherever you clone the repos on the server.
- Over SSH: run the flash and dumps inside `tmux` or `screen`, so a dropped connection doesn't kill a run half-way.

## 0. One-time setup

```sh
# Rust must come from rustup, not Homebrew: the repo's rust-toolchain.toml needs rustup.
rustup --version || curl https://sh.rustup.rs -sSf | sh
source ~/.cargo/env

rustup target add thumbv7em-none-eabi   # Cortex-M4, no FPU ABI
rustup component add llvm-tools          # used by cargo objcopy
cargo install cargo-binutils             # provides `cargo objcopy`

xcode-select --install                   # C compiler for the wrap tool (skip if already installed)

python3 -m venv ~/.venvs/bf && source ~/.venvs/bf/bin/activate
pip install pyserial
```

If you installed Rust with Homebrew, run `brew uninstall rust` first so that rustup's `cargo` wins in your `PATH`.

## 1. Get the sources (next to this repo)

```sh
cd ~/Documents/projekti
git clone https://github.com/sophiel-meow/bf-5rh-firmware-open
git -C bf-5rh-firmware-open checkout e52b236
git clone https://github.com/amoxu/Baofeng-UV-5RM-5RH-RE
```

## 2. Build the firmware

```sh
cd ~/Documents/projekti/bf-5rh-firmware-open
cargo build --release
cargo objcopy --release -- -O binary bf5rh-fw.bin
ls -l bf5rh-fw.bin        # expect ~57 KB; must be < 61440 bytes
```

You'll see about 11 warnings. They're normal.

## 3. Wrap it into a .BF

```sh
cd ~/Documents/projekti/Baofeng-UV-5RM-5RH-RE/reverse_engineering/uv5rm-wrap-tool
make
./uv5rm-wrap-tool -m wrap -i ~/Documents/projekti/bf-5rh-firmware-open/bf5rh-fw.bin \
                  -o ~/Documents/projekti/bf-5rh-firmware-open/bf5rh-fw.BF -f
```

Sanity check: decrypt the .BF again and compare it with the original binary.

```sh
cd ~/Documents/projekti/UV5RH_CFW
mkdir -p /tmp/bfcheck
python3 tools/unbf.py /tmp/bfcheck ../bf-5rh-firmware-open/bf5rh-fw.BF
cmp /tmp/bfcheck/bf5rh-fw.BF.r1.bin ../bf-5rh-firmware-open/bf5rh-fw.bin && echo ROUNDTRIP_OK
```

That should print `... 1 0xe094 0x0 SP 0x20004000 RV 0x80010d5 ...` followed by `ROUNDTRIP_OK`. **Don't flash if `cmp` reports a difference.**

## 4. Find the serial port

```sh
ls /dev/cu.*      # use the cu.* device, e.g. /dev/cu.usbserial-1410
```

Close any other serial terminal (screen, minicom, your handshake script) first, because only one program can hold the port.

## 5. Flash

1. Radio off, with the programming cable plugged in firmly.
2. **Hold the side key and power on.** You should see a blank LCD with the flashlight on, the same as your handshake test.
3. Run:
   ```sh
   cd ~/Documents/projekti/bf-5rh-firmware-open
   python3 tools/flash.py bf5rh-fw.BF /dev/cu.usbserial-XXXX
   ```
   Expected output: `handshake...`, `region1 ... declared packages: 57`, the chunks, `region2: empty, skipping ...`, `finished...`, then `succeed!`. The flashlight blinks while data flows (one toggle per frame).
4. **Don't press PTT or any key while it runs.**
5. On `succeed!` the radio resets into the new firmware.

**About the region-2 warning:** the script calls the empty region-2 path "unverified". The bootloader logic I disassembled accepts END right after region 1, and amoxu's dumper was a one-region .BF that was flashed successfully on real hardware. The stock region 2 code just stays where it is and goes unused.

**If it fails part-way:** don't panic, because the bootloader is never touched. Power off, enter flash mode again, and rerun the same command. A timeout on `handshake...` usually means the wrong port, that you're not in flash mode, or that another program has the port.

## 6. Right after the first boot: back up the NOR

Touch nothing on the radio. Then run:

```sh
cd ~/Documents/projekti/UV5RH_CFW
SOPHIEL=../bf-5rh-firmware-open/tools
PORT=/dev/cu.usbserial-XXXX
python3 tools/dump_nor.py $SOPHIEL $PORT dumps/cal_F000.bin --start 0xF000 --len 0x1000   # seconds
python3 tools/dump_nor.py $SOPHIEL $PORT dumps/nor_a.bin                                   # ~5-15 min
python3 tools/dump_nor.py $SOPHIEL $PORT dumps/nor_b.bin
shasum -a 256 dumps/*.bin   # nor_a and nor_b MUST match
```

Then **pull the battery** rather than using the power key. Copy `dumps/` somewhere else too, for example a USB stick or a private cloud folder.

If `dump_nor.py` says `no handshake ACK`, the firmware may not have reached its main loop yet. Wait until the screen is up, then retry.
