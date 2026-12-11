#!/bin/bash
# Tests of the EPM570 glue (iverilog 12):
#   tb_bdi_top: bdi_top with a 3.5 MHz Z80 bus and a model of a drive (Restore, Read Sector, Write Sector), the disk
#               at the nominal speed and 2 % off;
#   tb_fdd_glue: fdd_glue with SYSCLK switched at run time (half_alt), the separator locked at 28 and 24 MHz.
# The model is built with the macros of epm570/vg93_config.vh and the microcode ROM of rtl/ (not the UFM).
# Usage: sim/run_sim.sh
set -e
SIM="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$SIM")"
OUT="$SIM/build"
mkdir -p "$OUT"
cp "$ROOT/rtl/vg93-microcode-rom.hex" "$ROOT/epm570/vg93_config.vh" "$OUT/"
cd "$OUT"
FAIL=0
for S in 1.0 1.02 0.98; do
    iverilog -g2012 -I "$OUT" -I "$ROOT/rtl" -P tb_bdi_top.SPEED=$S -o tb_bdi_top \
        "$SIM/tb_bdi_top.v" "$ROOT"/rtl/vg93_*.v "$ROOT/epm570/fdd_glue.v" "$ROOT/epm570/bdi_top.v"
    vvp -n tb_bdi_top | tee tb_bdi_top_$S.log | grep "tb_bdi_top: "
    grep -q ": 0 errors" tb_bdi_top_$S.log || FAIL=1
done
for P in "0 1.0" "1 1.0" "0 1.02" "1 0.98"; do
    set -- $P
    iverilog -g2012 -P tb_fdd_glue.ALT=$1 -P tb_fdd_glue.SPEED=$2 -o tb_fdd_glue \
        "$SIM/tb_fdd_glue.v" "$ROOT/epm570/fdd_glue.v"
    vvp -n tb_fdd_glue | tee tb_fdd_glue_$1_$2.log | grep "tb_fdd_glue: "
    grep -q ": 0 errors" tb_fdd_glue_$1_$2.log || FAIL=1
done
[ $FAIL = 0 ] || { echo "SIMULATION FAILED"; exit 1; }
echo "SIMULATION PASSED"
