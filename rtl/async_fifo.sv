`timescale 1ns/1ps
// Original positional port and parameter order. DEPTH is a compatibility
// override. Zero selects depth from ADDR_WIDTH alone (default 16 words).
module async_fifo #(
    parameter int DATA_WIDTH = 8, DEPTH = 0,
    parameter int ADDR_WIDTH = DEPTH == 0 ? 4 : $clog2(DEPTH)
) (
    input logic wr_clk, rd_clk, rst_n, wr_en,
    input logic [DATA_WIDTH-1:0] wr_data,
    output logic full,
    input logic rd_en,
    output logic [DATA_WIDTH-1:0] rd_data,
    output logic empty
);
    initial if (DEPTH != 0 && (DEPTH < 4 || DEPTH != (1 << ADDR_WIDTH)))
        $fatal(1,"DEPTH must agree with ADDR_WIDTH and be a power of two >= 4");
    async_fifo_core #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_WIDTH),
                      .ENABLE_ALMOST(0)) core (
        .wr_clk, .rd_clk, .wr_reset_n(rst_n), .rd_reset_n(rst_n),
        .wr_en, .wr_data, .full, .rd_en, .rd_data, .empty,
        .almost_full(), .almost_empty()
    );
endmodule

module async_fifo_core #(
    parameter int DATA_WIDTH = 8, ADDR_WIDTH = 4,
    parameter bit ENABLE_ALMOST = 1,
    parameter int ALMOST_FULL_LEVEL = (1 << ADDR_WIDTH) - 1, ALMOST_EMPTY_LEVEL = 1
) (
    input logic wr_clk, rd_clk, wr_reset_n, rd_reset_n, wr_en,
    input logic [DATA_WIDTH-1:0] wr_data,
    output logic full,
    input logic rd_en,
    output logic [DATA_WIDTH-1:0] rd_data,
    output logic empty, almost_full, almost_empty
);
    localparam int DEPTH = 1 << ADDR_WIDTH;
    typedef logic [ADDR_WIDTH:0] ptr_t;
    initial begin
        if (DATA_WIDTH < 1 || ADDR_WIDTH < 2 || ADDR_WIDTH > 30)
            $fatal(1,"unsupported FIFO dimensions");
        if (ENABLE_ALMOST && (ALMOST_EMPTY_LEVEL < 0 || ALMOST_EMPTY_LEVEL > DEPTH ||
                              ALMOST_FULL_LEVEL < 0 || ALMOST_FULL_LEVEL > DEPTH))
            $fatal(1,"watermark outside FIFO capacity");
    end

    // Reset-domain crossing: either independent input flushes the whole FIFO.
    // Async assertion, two local clock edges to release each reset tree.
    wire flush_n = wr_reset_n && rd_reset_n;
    (* ASYNC_REG = "TRUE" *) logic [1:0] wr_pipe, rd_pipe;
    always_ff @(posedge wr_clk or negedge flush_n)
        if (!flush_n) wr_pipe <= '0; else wr_pipe <= {wr_pipe[0],1'b1};
    always_ff @(posedge rd_clk or negedge flush_n)
        if (!flush_n) rd_pipe <= '0; else rd_pipe <= {rd_pipe[0],1'b1};
    wire wr_rst_n = wr_pipe[1];
    wire rd_rst_n = rd_pipe[1];

    function automatic ptr_t gray(input ptr_t b);
`ifdef FIFO_MUT_BINARY
        gray = b; // coherent binary transport; no Gray encoding on the bus
`else
        gray = (b >> 1) ^ b;
`endif
    endfunction
    function automatic ptr_t binary(input ptr_t g);
`ifdef FIFO_MUT_BINARY
        binary = g;
`else
        for (int i=0; i<=ADDR_WIDTH; i++) binary[i] = ^(g >> i);
`endif
    endfunction
    ptr_t wr_bin, rd_bin, wr_gray, rd_gray;
    (* ASYNC_REG = "TRUE" *) ptr_t rd_gray_sync1, rd_gray_sync2;
    (* ASYNC_REG = "TRUE" *) ptr_t wr_gray_sync1, wr_gray_sync2;
    // Read pointer crosses to write clock. Only stage two feeds consumers.
    always_ff @(posedge wr_clk or negedge wr_rst_n)
        if (!wr_rst_n) begin rd_gray_sync1 <= '0; rd_gray_sync2 <= '0; end
        else begin rd_gray_sync1 <= rd_gray; rd_gray_sync2 <= rd_gray_sync1; end
    // Write pointer crosses to read clock in the opposite direction.
    always_ff @(posedge rd_clk or negedge rd_rst_n)
        if (!rd_rst_n) begin wr_gray_sync1 <= '0; wr_gray_sync2 <= '0; end
        else begin wr_gray_sync1 <= wr_gray; wr_gray_sync2 <= wr_gray_sync1; end

    wire wr_fire = wr_en && !full;
    wire rd_fire = rd_en && !empty;
    wire ptr_t wn = wr_bin + ptr_t'(wr_fire);
    wire ptr_t rn = rd_bin + ptr_t'(rd_fire);
    wire ptr_t wg = gray(wn);
    wire ptr_t rg = gray(rn);
    // Negative controls for verification. Choose at most one per build.
`ifdef FIFO_MUT_ONE_FF
    wire ptr_t r_seen = rd_gray_sync1;
    wire ptr_t w_seen = wr_gray_sync1;
`elsif FIFO_MUT_RAW
    wire ptr_t r_seen = rd_gray;
    wire ptr_t w_seen = wr_gray;
`else
    wire ptr_t r_seen = rd_gray_sync2;
    wire ptr_t w_seen = wr_gray_sync2;
`endif
    localparam ptr_t FULL_MASK = ptr_t'(3) << (ADDR_WIDTH-1);
`ifdef FIFO_MUT_BINARY
    wire at_capacity = wn == (r_seen ^ ptr_t'(DEPTH));
`elsif FIFO_MUT_LATE_FULL
    wire at_capacity = gray(wn - 1'b1) == (r_seen ^ FULL_MASK);
`else
    wire at_capacity = wg == (r_seen ^ FULL_MASK);
`endif

    // Payload CDC: dual-clock storage. The synchronised pointer publishes a
    // completed write; a slot is not reused until the read pointer returns.
    logic [DATA_WIDTH-1:0] mem [0:DEPTH-1];
    always_ff @(posedge wr_clk)
        if (wr_fire) mem[wr_bin[ADDR_WIDTH-1:0]] <= wr_data;
    always_ff @(posedge wr_clk or negedge wr_rst_n)
        if (!wr_rst_n) begin
            wr_bin <= '0; wr_gray <= '0; full <= 1; almost_full <= ENABLE_ALMOST;
        end else begin
            wr_bin <= wn; wr_gray <= wg; full <= at_capacity;
            almost_full <= ENABLE_ALMOST && (ptr_t'(wn - binary(r_seen)) >= ptr_t'(ALMOST_FULL_LEVEL));
        end
    always_ff @(posedge rd_clk or negedge rd_rst_n)
        if (!rd_rst_n) begin
            rd_bin <= '0; rd_gray <= '0; empty <= 1; almost_empty <= ENABLE_ALMOST;
            rd_data <= '0;
        end else begin
            rd_bin <= rn; rd_gray <= rg; empty <= rg == w_seen;
            almost_empty <= ENABLE_ALMOST && (ptr_t'(binary(w_seen) - rn) <= ptr_t'(ALMOST_EMPTY_LEVEL));
            if (rd_fire) rd_data <= mem[rd_bin[ADDR_WIDTH-1:0]];
        end
endmodule
