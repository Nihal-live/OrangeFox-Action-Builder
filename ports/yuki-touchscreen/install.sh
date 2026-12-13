#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: $0 KERNEL_SOURCE_ROOT" >&2
  exit 2
fi
KERNEL_ROOT=$(realpath "$1")
PORT_ROOT=$(cd "$(dirname "$0")" && pwd)
TS_ROOT="$KERNEL_ROOT/drivers/input/touchscreen"

# Replace the complete Imperial-X FT8756 driver directory with the pinned
# Yuki copy. This deliberately includes Yuki's test and firmware subtrees.
rm -rf "$TS_ROOT/ft8756_spi"
cp -a "$PORT_ROOT/drivers/input/touchscreen/ft8756_spi" "$TS_ROOT/ft8756_spi"

# The Yuki core uses these LCT touchscreen-common services. Bring just those
# six helper implementations and their headers; do not import Yuki's unrelated
# touchscreen drivers or the optional aaabbb touch-feature subsystem.
for f in lct_tp_gesture.c lct_tp_gesture.h \
         lct_tp_grip_area.c lct_tp_grip_area.h \
         lct_tp_info.c lct_tp_info.h \
         lct_tp_palm.c lct_tp_palm.h \
         lct_tp_selftest.c lct_tp_selftest.h \
         lct_tp_work.c lct_tp_work.h; do
  cp -f "$PORT_ROOT/drivers/input/touchscreen/$f" "$TS_ROOT/$f"
done

python3 - "$TS_ROOT/Kconfig" "$TS_ROOT/Makefile" <<'PY'
from pathlib import Path
import sys

kconfig, makefile = map(Path, sys.argv[1:])
k = kconfig.read_text()
if "config TOUCHSCREEN_COMMON" not in k:
    anchor = 'if INPUT_TOUCHSCREEN\n'
    if anchor not in k:
        raise SystemExit("cannot locate INPUT_TOUCHSCREEN block in Kconfig")
    common = '''if INPUT_TOUCHSCREEN

config TOUCHSCREEN_COMMON
\tbool "miatoll touchscreen helper interfaces"
\tdepends on SPI
\tdefault n
\thelp
\t  Build the LCT helper services required by the Yuki FT8756 driver.

'''
    k = k.replace(anchor, common, 1)
kconfig.write_text(k)

m = makefile.read_text()
if "obj-$(CONFIG_TOUCHSCREEN_COMMON) += lct_tp_info.o" not in m:
    anchor = "obj-$(CONFIG_TOUCHSCREEN_FTS_SPI)"
    idx = m.find(anchor)
    if idx < 0:
        raise SystemExit("cannot locate TOUCHSCREEN_FTS_SPI entry in Makefile")
    helpers = '''obj-$(CONFIG_TOUCHSCREEN_COMMON) += lct_tp_info.o
obj-$(CONFIG_TOUCHSCREEN_COMMON) += lct_tp_selftest.o
obj-$(CONFIG_TOUCHSCREEN_COMMON) += lct_tp_gesture.o
obj-$(CONFIG_TOUCHSCREEN_COMMON) += lct_tp_grip_area.o
obj-$(CONFIG_TOUCHSCREEN_COMMON) += lct_tp_work.o
obj-$(CONFIG_TOUCHSCREEN_COMMON) += lct_tp_palm.o

'''
    m = m[:idx] + helpers + m[idx:]
makefile.write_text(m)
PY

echo "Installed Yuki FT8756 touchscreen driver into $KERNEL_ROOT"
sha256sum "$TS_ROOT/ft8756_spi/focaltech_core.c" "$TS_ROOT/ft8756_spi/focaltech_config.h"
