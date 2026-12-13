# Upstream code in this repo

| Path | Source | Commit | License |
|---|---|---|---|
| `firmware/` | [sophiel-meow/bf-5rh-firmware-open](https://github.com/sophiel-meow/bf-5rh-firmware-open) | `e52b236` (2026-09-06, "spectrum app") | GPL-3.0 (`firmware/LICENSE`) |
| `tools/wrap/` | [amoxu/Baofeng-UV-5RM-5RH-RE](https://github.com/amoxu/Baofeng-UV-5RM-5RH-RE) `reverse_engineering/uv5rm-wrap-tool` | `master` as of 2026-12-13 | BSD-3-Clause (`tools/wrap/LICENSE`) |

Both were copied in as plain files, without their git history.

Local changes to `firmware/`:
- removed `make.sh`. The top-level `Makefile` replaces it.
- `tools/cps_proto.py`: added a 250 ms settle delay after opening the port, and raised the number of handshake attempts from 5 to 10.

Because `firmware/` is GPL-3.0, anything distributed from this repo that is built from it must be distributed under GPL-3.0 too.

To pull upstream changes later, diff against a fresh clone of the upstream at a newer commit and port the changes over by hand.
