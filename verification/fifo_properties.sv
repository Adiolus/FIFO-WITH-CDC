`timescale 1ns/1ps
module fifo_properties #(parameter int W=8, A=4, AF=15, AE=1, parameter bit FLAGS=1) (
    input logic wr_clk, rd_clk, wr_rst_n, rd_rst_n, wr_en, rd_en, full, empty,
                almost_full, almost_empty,
    input logic [W-1:0] wr_data, rd_data,
    input logic [A:0] wr_bin, rd_bin, wr_gray, rd_gray, r_seen, w_seen
);
    typedef logic [A:0] ptr_t;
    localparam int DEPTH=1<<A;
    wire put=wr_en && !full;
    wire take=rd_en && !empty;
    // Verification-only observers. The two counters count public handshakes
    // independently of the DUT. Their modular difference is true occupancy
    // until the first capacity violation, which is reported at that edge.
    ptr_t writes, reads;
    logic [W-1:0] shadow[DEPTH];
    always_ff @(posedge wr_clk or negedge wr_rst_n)
        if (!wr_rst_n) writes<='0; else if (put) writes<=writes+1'b1;
    always_ff @(posedge rd_clk or negedge rd_rst_n)
        if (!rd_rst_n) reads<='0; else if (take) reads<=reads+1'b1;
    // Preserve the oldest reference copy even if a faulty writer overruns it.
    always_ff @(posedge wr_clk)
        if (wr_rst_n && put && ptr_t'(writes-reads) < ptr_t'(DEPTH)) shadow[writes[A-1:0]]<=wr_data;
    wire [W-1:0] oldest=shadow[reads[A-1:0]];
    wire ptr_t level=writes-reads;
    function automatic ptr_t gray(ptr_t b); return b^(b>>1); endfunction
    function automatic ptr_t binary(ptr_t g);
        ptr_t b;
        for (int i=0;i<=A;i++) b[i]=^(g>>i);
        return b;
    endfunction

    // Independent history specifies the digital crossing latency. These
    // observers are never used to drive or inhibit the DUT.
    ptr_t r1,r2,w1,w2;
    always_ff @(posedge wr_clk or negedge wr_rst_n)
        if (!wr_rst_n) begin r1<=0; r2<=0; end
        else begin r1<=rd_gray; r2<=r1; end
    always_ff @(posedge rd_clk or negedge rd_rst_n)
        if (!rd_rst_n) begin w1<=0; w2<=0; end
        else begin w1<=wr_gray; w2<=w1; end
    wire ptr_t next_w=writes+ptr_t'(put), next_r=reads+ptr_t'(take);
    wire ptr_t used_w=next_w-binary(r2), used_r=binary(w2)-next_r;
    bit [8:0] failed;
    string names[9]='{"overflow","underflow","data","gray","pointer","safe_flags",
                         "two_stage","flag_equation","watermark"};
    int seed;
    initial if (!$value$plusargs("SEED=%d",seed)) seed=1;
    task automatic mark(int i);
        if (!failed[i]) $display("SVA_HIT %s seed=%0d time=%0t",names[i],seed,$time);
        failed[i]=1;
    endtask
    task automatic report();
        for (int i=0;i<9;i++) $display("PROPERTY %s failures_seen=%0d",names[i],failed[i]);
    endtask

    // The cover antecedents use actual transfers / boundary visits so idle
    // cycles cannot satisfy a scenario through vacuous implication.
`define WCHECK(id,idx,p,c) \
    id: assert property (@(posedge wr_clk) disable iff (!wr_rst_n) p) else mark(idx); \
    id``_cover: cover property (@(posedge wr_clk) disable iff (!wr_rst_n) c);
`define RCHECK(id,idx,p,c) \
    id: assert property (@(posedge rd_clk) disable iff (!rd_rst_n) p) else mark(idx); \
    id``_cover: cover property (@(posedge rd_clk) disable iff (!rd_rst_n) c);
    `WCHECK(no_overflow,0,put |-> level < ptr_t'(DEPTH),full && wr_en)
    `RCHECK(no_underflow,1,take |-> level != 0,empty && rd_en)
    `RCHECK(ordered_data,2,take |=> rd_data == $past(oldest),take)
    `WCHECK(wgray_step,3,1'b1 |=> $onehot0(wr_gray ^ $past(wr_gray)),put && (&wr_bin[A-1:0]))
    `RCHECK(rgray_step,3,1'b1 |=> $onehot0(rd_gray ^ $past(rd_gray)),take && (&rd_bin[A-1:0]))
    `WCHECK(wgray_value,3,wr_gray == gray(wr_bin),wr_bin[A])
    `RCHECK(rgray_value,3,rd_gray == gray(rd_bin),rd_bin[A])
    `WCHECK(wpointer,4,wr_bin == writes,put && (&wr_bin))
    `RCHECK(rpointer,4,rd_bin == reads,take && (&rd_bin))
    `WCHECK(safe_full,5,level == ptr_t'(DEPTH) |-> full,level == ptr_t'(DEPTH))
    `RCHECK(safe_empty,5,level == 0 |-> empty,level == 0)
    `WCHECK(rpointer_latency,6,r_seen == r2,r1 != r2)
    `RCHECK(wpointer_latency,6,w_seen == w2,w1 != w2)
    `WCHECK(full_equation,7,1'b1 |=> full == $past(used_w == ptr_t'(DEPTH)),full)
    `RCHECK(empty_equation,7,1'b1 |=> empty == $past(used_r == 0),empty)
    `WCHECK(watermark_w,8,1'b1 |=> almost_full == $past(FLAGS && used_w >= ptr_t'(AF)),almost_full)
    `RCHECK(watermark_r,8,1'b1 |=> almost_empty == $past(FLAGS && used_r <= ptr_t'(AE)),almost_empty)
`undef WCHECK
`undef RCHECK
endmodule

bind async_fifo_core fifo_properties #(
    .W(DATA_WIDTH),.A(ADDR_WIDTH),.AF(ALMOST_FULL_LEVEL),.AE(ALMOST_EMPTY_LEVEL),.FLAGS(ENABLE_ALMOST)
) checker_i (.*);
