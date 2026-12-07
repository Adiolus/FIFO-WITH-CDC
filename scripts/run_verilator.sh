#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=${OUT_DIR:-"$PWD/build/verilator"}
mkdir -p "$out"
verilator --binary --timing --assert -j 4 --top-module tb_reset_contract \
    --Mdir "$out/reset" rtl/async_fifo.sv tb/tb_reset_contract.sv
"$out/reset/Vtb_reset_contract"
verilator --binary --timing --assert -j 4 --top-module tb_async_fifo \
    +define+FIFO_SVA --Mdir "$out/fifo" rtl/async_fifo.sv verification/fifo_properties.sv tb/tb_async_fifo.sv
for seed in 1 17 2026; do
    for ratio in 0 1 2 3; do
        "$out/fifo/Vtb_async_fifo" "+SEED=$seed" "+RATIO=$ratio"
    done
done
