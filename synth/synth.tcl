set top async_fifo_core
set profile $::env(PROFILE)
set lib $::env(LIBERTY)
yosys read_verilog -sv rtl/async_fifo.sv
if {$profile eq "small"} {
    yosys chparam -set DATA_WIDTH 4 -set ADDR_WIDTH 2 $top
} elseif {$profile ne "default"} {error "unknown profile"}
yosys hierarchy -check -top $top
yosys proc
yosys select -assert-none {t:$dlatch} {t:$adlatch} {t:$dlatchsr}
yosys synth -top $top -noabc
yosys check -assert
yosys select -assert-none {t:$_*LATCH*}
puts "PASS no inferred latches ($profile)"
yosys dfflibmap -liberty $lib
yosys abc -liberty $lib
yosys clean
yosys tee -o synth/logs/$profile-stat.log stat -liberty $lib
yosys splitnets
yosys clean -purge
yosys write_verilog -noattr -noexpr -nohex -nodec synth/build/$profile.v
