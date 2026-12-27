# Dual-clock asynchronous FIFO

The original `async_fifo` module retains its name, port order and port names. Writes transfer on rising `wr_clk` when `wr_en && !full`. Reads transfer on rising `rd_clk` when `rd_en && !empty`. The accepted read updates registered `rd_data` after that edge. The repaired write interface keeps `full` asserted through reset release.

## Design

| Module | Interface |
|---|---|
| `async_fifo` | Original single `rst_n` interface. Parameters retain the order `DATA_WIDTH, DEPTH, ADDR_WIDTH`. Legacy power-of-two `DEPTH` overrides work. The default `DEPTH=0` selects sizing by `ADDR_WIDTH`. |
| `async_fifo_core` | Separate active-low `wr_reset_n` and `rd_reset_n` inputs. Either input flushes outstanding data from both sides. Each domain synchronises its own release. Adds `almost_full` and `almost_empty`. |

Depth is `2**ADDR_WIDTH` words, with a minimum of four. The default is 16 × 8. Local binary counters address storage. Only registered Gray pointers cross the domains, through two destination flops per bit. The write clock owns full, and the read clock owns empty.

The registered watermark outputs compare local occupancy estimates to inclusive thresholds. `ALMOST_FULL_LEVEL` defaults to depth minus one, and `ALMOST_EMPTY_LEVEL` defaults to one. Set `ENABLE_ALMOST=0` to tie both outputs low. Delayed remote pointers make the write estimate conservative about free space and the read estimate conservative about available data.

[Baseline audit](docs/audit.md) · [Interview Q&A and FIFO sizing example](docs/design_notes.md)

## Verification results

The original testbench passed on the baseline, but its queue excluded writes using a private reset signal. A public-interface regression on the same RTL reported `ORDER ERROR expected=00 got=02`. The repaired wrapper reported `RESET PASS accepted=5 delivered=5`.

Verilator 5.032 ran seeds **1, 17, 2026**, each with a faster writer (4/12 ns write/read periods), faster reader (12/4 ns), equal phases and rates (6/6 ns), and drifting phase (6 ns write, seeded variable read half-periods of 2–5 ns). Each run completed 100,000 accepted reads during the random phase alone. Directed tests hold enables through reset release, fill and drain, attempt blocked transfers, drive coincident boundary requests, and assert each reset during traffic.

| Seed | Accepted writes | Checked reads | Words intentionally flushed | Testbench errors |
|---|---:|---:|---:|---:|
| 1 | 400,195 | 400,101 | 94 | 0 |
| 17 | 400,201 | 400,107 | 94 | 0 |
| 2026 | 400,192 | 400,098 | 94 | 0 |

Across those 12 runs, 1,200,306 words were checked in FIFO order, and all nine bound SVA families stayed clean. A separate 13-bit, four-word instance passed seed 29 at equal clocks. The transaction generator and driver are separate from the public-pin monitor. The reference queue uses pre-edge handshakes and checks registered data after the clock update. Each comparison also checks capacity before a simultaneous read can free a slot. [Regression logs](verification/logs/)

### Mutation results

Each run compiles one fault into the RTL. The Golden control and all mutants receive the same seed (17), directions, reset tests and four clock schedules. Checks continue after a mismatch to record which independent monitors detect the fault. The table lists **all** families that fired in this experiment. Omitted families remained clean. [Mutation output](verification/logs/mutations.log)

| Variant | Bound SVA families that fired | Reference queue alarms | Outcome |
|---|---|---|---|
| Golden control | None | None | Pass |
| Binary crossing, matching binary flag arithmetic | Gray encoding/step, flag equation, watermark | None | Killed |
| One effective synchroniser stage | Two-stage history, flag equation, watermark | None | Killed |
| Unsynchronised remote pointers feeding flags | Two-stage history, flag equation, watermark | None | Killed |
| Full one slot late | Overflow, safe flag, flag equation, ordered data | Capacity and data | Killed |

The pointer-count and underflow SVA families stayed clean for every mutant. The one-stage and raw-pointer variants differ in crossing latency, although the same assertion families detect both. The scoreboard alone killed one of four mutants. The SVA bind compares source Gray transitions, independently reconstructed destination histories, modular accepted-transfer counts, conservative flags, and data from a verification-only shadow memory.

### Functional coverage

The Questa covergroup samples true queue fill, full and empty flags, simultaneous requests at both occupancy boundaries, and all four clock regimes. Slang successfully elaborated the coverage configuration. Questa was unavailable, so functional percentages, UCDB holes, and assertion-cover hit counts are unmeasured. The regression logs report observed comparison results.

### Sky130 synthesis and timing

Yosys 0.52 mapped the extended core, including both watermark outputs, to Sky130 HD typical 25 °C, 1.80 V. OpenSTA 2.0.17 used 10 ns write and 14 ns read clocks, 1 ns I/O budgets and 10 fF output loads. Each slack is the worst reported setup path in its clock group. [Full Yosys statistics and STA paths](synth/logs/)

| Configuration | Mapped cells | Flip-flops incl. storage | Inferred latches | Write slack | Read slack |
|---|---:|---:|---:|---:|---:|
| 16 × 8 default | 388 | 182 | 0 | +7.309 ns | +10.592 ns |
| 4 × 4 small | 107 | 50 | 0 | +7.797 ns | +11.432 ns |

The SDC groups the clocks as asynchronous. These are pre-layout, single-corner setup results. Physical Gray-bus skew, reset recovery/removal at the external interface, post-route timing, metastability MTBF and SRAM macro timing are outside the measured scope.

## Reproduce

From the repository root, use Verilator with a C++ compiler, GNU Make, Bash and Python 3. Full regression output goes to stdout. The mutation runner keeps one transcript per variant and ratio under `build/mutations/`.

```sh
./scripts/run_verilator.sh
./scripts/mutations.py
```

With a licensed Questa installation, the following command runs the same seeds and ratios and writes the merged UCDB and detailed report to `build/questa/`.

```sh
vsim -c -do scripts/run.do
```

For synthesis, install Yosys with ABC and OpenSTA. Use the pinned Liberty below to reproduce the tables.

```sh
rev=79e67247dd4d713a542a13510cb23fe616e6c851
lib=sky130_fd_sc_hd__tt_025C_1v80.lib
curl -fL "https://raw.githubusercontent.com/The-OpenROAD-Project/OpenROAD-flow-scripts/$rev/flow/platforms/sky130hd/lib/$lib" -o "/tmp/$lib"
echo "ec0e1067a35c8bf20b11e58d1e8ac53326067e4dac84a125cc1b917a3518d0d9  /tmp/$lib" | sha256sum -c -
LIBERTY="/tmp/$lib" ./synth/run.sh
```
