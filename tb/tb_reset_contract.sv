`timescale 1ns/1ps
module tb_reset_contract;
    logic wr_clk=0, rd_clk=0, rst_n=1, wr_en=0, rd_en=0;
    logic [7:0] wr_data, rd_data;
    logic full, empty;
    int offered, delivered;
    logic [7:0] expected[$];
    async_fifo dut(.*);
    always #5 wr_clk=~wr_clk;
    always #7 rd_clk=~rd_clk;
    always @(posedge wr_clk)
        if (rst_n && wr_en && !full) begin expected.push_back(wr_data); offered++; end
    always @(posedge rd_clk)
        if (rst_n && rd_en && !empty) begin
            logic [7:0] word;
            word=expected.pop_front(); delivered++;
            #1;
            if (rd_data !== word) $display("ORDER ERROR expected=%h got=%h",word,rd_data);
            if (rd_data !== word) $fatal(1,"reset release lost a write");
        end
    initial begin
        #1; rst_n=0; #30; rst_n=1; wr_en=1;
        repeat (8) begin @(negedge wr_clk); wr_data++; end
        wr_en=0; rd_en=1; repeat(20) @(negedge rd_clk);
        if (offered==0 || expected.size()!=0) $fatal(1,"missing deliveries");
        $display("RESET PASS accepted=%0d delivered=%0d",offered,delivered); $finish;
    end
endmodule
