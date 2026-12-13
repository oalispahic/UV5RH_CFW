# UV5RH_CFW top-level build.
#   make setup              one-time: Rust target/components, cargo-binutils, python deps
#   make                    build firmware -> build/bf5rh-fw.bin -> wrap -> build/bf5rh-fw.BF (+ roundtrip check)
#   make ping PORT=...      bootloader handshake only, prints raw RX (PING_ARGS='--dtr 0 --rts 0')
#   make flash PORT=...     flash build/bf5rh-fw.BF via the stock bootloader (radio in flash mode!)
#   make dump-cal PORT=...  dump 4 KB calibration block (CFW must be running)
#   make dump-nor PORT=...  two full 2 MB NOR dumps + compare
PORT ?= /dev/ttyUSB0
PY   ?= python3
FW   := firmware
OUT  := build
WRAP := tools/wrap/uv5rm-wrap-tool
APP_MAX := 61440

.PHONY: all setup firmware ping cps-ping flash dump-cal dump-nor clean FORCE
all: $(OUT)/bf5rh-fw.BF

setup:
	cd $(FW) && rustup target add thumbv7em-none-eabi && rustup component add llvm-tools
	cargo install cargo-binutils
	$(PY) -m pip install -r requirements.txt

$(WRAP): tools/wrap/main.c tools/wrap/encrypt.c tools/wrap/encrypt.h
	$(MAKE) -C tools/wrap

$(OUT)/bf5rh-fw.bin: FORCE
	@mkdir -p $(OUT)
	cd $(FW) && cargo build --release && cargo objcopy --release -- -O binary ../$(OUT)/bf5rh-fw.bin
	@$(PY) -c "import os,sys; n=os.path.getsize('$@'); print(f'app size: {n} / $(APP_MAX) bytes'); sys.exit(n > $(APP_MAX))" \
	  || (echo 'ERROR: app image exceeds 60 KB application area'; exit 1)

$(OUT)/bf5rh-fw.BF: $(OUT)/bf5rh-fw.bin $(WRAP)
	$(WRAP) -m wrap -i $< -o $@ -f
	@mkdir -p $(OUT)/check
	$(PY) tools/unbf.py $(OUT)/check $@
	@cmp $(OUT)/check/bf5rh-fw.BF.r1.bin $< && echo 'ROUNDTRIP_OK: .BF decrypts back to the built binary'

ping:
	$(PY) tools/bl_ping.py $(PORT) $(PING_ARGS)

cps-ping:
	$(PY) tools/bl_ping.py $(PORT) --cps --wait 3 $(PING_ARGS)

flash: $(OUT)/bf5rh-fw.BF
	@echo "Radio must be in flash mode (hold side key + power on). Do not press PTT."
	$(PY) $(FW)/tools/flash.py $< $(PORT)

dump-cal:
	@mkdir -p dumps
	$(PY) tools/dump_nor.py $(FW)/tools $(PORT) dumps/cal_F000.bin --start 0xF000 --len 0x1000

dump-nor:
	@mkdir -p dumps
	$(PY) tools/dump_nor.py $(FW)/tools $(PORT) dumps/nor_a.bin
	$(PY) tools/dump_nor.py $(FW)/tools $(PORT) dumps/nor_b.bin
	@cmp dumps/nor_a.bin dumps/nor_b.bin && echo 'DUMPS MATCH' || (echo 'DUMPS DIFFER - do not trust them, re-dump'; exit 1)

clean:
	rm -rf $(OUT)
	$(MAKE) -C tools/wrap clean
	cd $(FW) && cargo clean
