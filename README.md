# Asynchronous FIFO with CDC Verification

## Contents
- `rtl/async_fifo.sv`: parameterized asynchronous FIFO RTL.
- `tb/tb_async_fifo.sv`: self-checking testbench with unrelated clocks, a queue scoreboard, directed boundary tests, wraparound, randomized concurrent traffic, and basic SVA.
- `scripts/run.do`: QuestaSim/ModelSim command script.

## Interface contract
- `rst_n`: active-low reset; asynchronous assertion and independently synchronized deassertion in the write/read clock domains.
- `wr_en && !full` at a write-clock edge accepts a write.
- `rd_en && !empty` at a read-clock edge accepts a read.
- `rd_data` is registered and updates after an accepted read.
- `DEPTH` must be a power of two and at least 4.
- The default is 8-bit data and depth 16.

## Run in QuestaSim
From the project root:
```tcl
do scripts/run.do
```
Or compile/run manually:
```tcl
vlib work
vlog -sv rtl/async_fifo.sv tb/tb_async_fifo.sv
vsim -voptargs=+acc work.tb_async_fifo
run -all
```

## Important engineering notes
1. This is a strong educational baseline, not a claim of tape-out readiness.
2. The design synchronizes Gray-coded pointers through two flip-flops. Physical metastability cannot be proven absent by RTL simulation.
3. For a real FPGA/ASIC implementation, review CDC reports, synchronizer placement/attributes, timing constraints, reset methodology, and the target memory inference requirements.
4. The testbench uses independent write/read clocks and exercises reset, empty read attempts, fill-to-full, full write attempts, drain, wraparound, and randomized concurrent traffic.
5. Confirm the exact QuestaSim version supports the SVA syntax used. If assertions are unsupported by your simulator setup, temporarily compile the RTL and testbench without the property block, then run equivalent procedural checks.
6. Before submission, run the testbench in your actual simulator, inspect the transcript/waveforms, and record the exact tool version and results. Do not report a pass without running it.
