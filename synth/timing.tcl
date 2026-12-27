read_liberty $::env(LIBERTY)
read_verilog synth/build/$::env(PROFILE).v
link_design async_fifo_core
read_sdc synth/fifo.sdc
foreach domain {wr_clk rd_clk} {
    puts "Worst setup path in $domain"
    report_checks -path_group $domain -path_delay max -group_count 1 -digits 3
}
exit
