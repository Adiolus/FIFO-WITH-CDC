# From the repository root: vsim -c -do scripts/run.do
onerror {quit -code 1}
file mkdir build/questa
set root [pwd]
cd build/questa
if {![file isdirectory work]} {vlib work}
vlog -sv +define+FIFO_SVA +define+QUESTA_COVERAGE $root/rtl/async_fifo.sv $root/verification/fifo_properties.sv $root/verification/fifo_coverage.sv $root/tb/tb_async_fifo.sv
set databases {}
foreach seed {1 17 2026} {
    foreach ratio {0 1 2 3} {
        vsim -coverage -assertcover -voptargs=+acc -onfinish stop work.tb_async_fifo +SEED=$seed +RATIO=$ratio
        run -all
        if {[examine -radix decimal sim:/tb_async_fifo/passed] != 1} {quit -code 1}
        set db seed${seed}_ratio${ratio}.ucdb
        coverage save $db
        lappend databases $db
        quit -sim
    }
}
exec vcover merge merged.ucdb {*}$databases
exec vcover report -details -cvg merged.ucdb > coverage.log
quit -code 0
