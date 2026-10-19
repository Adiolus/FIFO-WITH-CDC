transcript on
if {[file exists work]} {
    vdel -lib work -all
}
vlib work
vlog -sv rtl/async_fifo.sv tb/tb_async_fifo.sv
vsim -voptargs=+acc work.tb_async_fifo
run -all
quit -f
