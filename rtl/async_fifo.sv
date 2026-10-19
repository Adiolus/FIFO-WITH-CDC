`timescale 1ns/1ps

// Asynchronous FIFO using Gray-coded pointers and two-flop CDC synchronizers.
// Interface contract:
// - wr_en is accepted only when full==0.
// - rd_en is accepted only when empty==0.
// - rdata is registered and updates after an accepted read.
// - DEPTH must be a power of two and >= 4.
// Reset is active-low asynchronous assertion. Deassertion is synchronized
// independently into each clock domain.
module async_fifo #(
    parameter int DATA_WIDTH = 8,
    parameter int DEPTH      = 16,
    parameter int ADDR_WIDTH = $clog2(DEPTH)
) (
    input  logic                  wr_clk,
    input  logic                  rd_clk,
    input  logic                  rst_n,

    input  logic                  wr_en,
    input  logic [DATA_WIDTH-1:0] wr_data,
    output logic                  full,

    input  logic                  rd_en,
    output logic [DATA_WIDTH-1:0] rd_data,
    output logic                  empty
);

    localparam int PTR_WIDTH = ADDR_WIDTH + 1;

    // Elaboration-time parameter checks. DEPTH must be a power of two >= 4.
    initial begin
        if (DEPTH < 4)
            $fatal(1, "async_fifo: DEPTH must be >= 4");
        if ((DEPTH & (DEPTH - 1)) != 0)
            $fatal(1, "async_fifo: DEPTH must be a power of two");
        if (ADDR_WIDTH != $clog2(DEPTH))
            $fatal(1, "async_fifo: ADDR_WIDTH must equal $clog2(DEPTH)");
    end

    logic wr_rst_n, rd_rst_n;

    // Reset synchronizers: asynchronous assertion, synchronous deassertion.
    (* ASYNC_REG = "TRUE" *) logic [1:0] wr_reset_pipe;
    (* ASYNC_REG = "TRUE" *) logic [1:0] rd_reset_pipe;

    always_ff @(posedge wr_clk or negedge rst_n) begin
        if (!rst_n)
            wr_reset_pipe <= 2'b00;
        else
            wr_reset_pipe <= {wr_reset_pipe[0], 1'b1};
    end

    always_ff @(posedge rd_clk or negedge rst_n) begin
        if (!rst_n)
            rd_reset_pipe <= 2'b00;
        else
            rd_reset_pipe <= {rd_reset_pipe[0], 1'b1};
    end

    assign wr_rst_n = wr_reset_pipe[1];
    assign rd_rst_n = rd_reset_pipe[1];

    // Storage is written in the write domain and read on accepted reads.
    // This coding style is suitable for simulation and commonly maps to
    // registers/distributed RAM; a target FPGA/ASIC memory may need adaptation.
    logic [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    logic [PTR_WIDTH-1:0] wr_bin, wr_gray;
    logic [PTR_WIDTH-1:0] rd_bin, rd_gray;

    logic [PTR_WIDTH-1:0] wr_bin_next, wr_gray_next;
    logic [PTR_WIDTH-1:0] rd_bin_next, rd_gray_next;

    (* ASYNC_REG = "TRUE" *) logic [PTR_WIDTH-1:0] rd_gray_sync1, rd_gray_sync2;
    (* ASYNC_REG = "TRUE" *) logic [PTR_WIDTH-1:0] wr_gray_sync1, wr_gray_sync2;

    logic full_next, empty_next;
    logic wr_fire, rd_fire;

    assign wr_fire = wr_en && !full;
    assign rd_fire = rd_en && !empty;

    // Pointer next-state logic. Only accepted operations advance pointers.
    always_comb begin
        wr_bin_next  = wr_bin + PTR_WIDTH'(wr_fire);
        wr_gray_next = (wr_bin_next >> 1) ^ wr_bin_next;

        rd_bin_next  = rd_bin + PTR_WIDTH'(rd_fire);
        rd_gray_next = (rd_bin_next >> 1) ^ rd_bin_next;
    end

    // Write-side pointer and full flag.
    always_ff @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            wr_bin <= '0;
            wr_gray <= '0;
            full <= 1'b0;
        end else begin
            wr_bin <= wr_bin_next;
            wr_gray <= wr_gray_next;
            full <= full_next;
            if (wr_fire)
                mem[wr_bin[ADDR_WIDTH-1:0]] <= wr_data;
        end
    end

    // Full when next write Gray pointer equals synchronized read Gray pointer
    // with the top two Gray bits inverted (standard power-of-two async FIFO).
    always_comb begin
        full_next = (wr_gray_next ==
                     {~rd_gray_sync2[PTR_WIDTH-1:PTR_WIDTH-2],
                       rd_gray_sync2[PTR_WIDTH-3:0]});
    end

    // Read-side pointer and empty flag. Read data is registered on accepted read.
    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            rd_bin <= '0;
            rd_gray <= '0;
            empty <= 1'b1;
            rd_data <= '0;
        end else begin
            rd_bin <= rd_bin_next;
            rd_gray <= rd_gray_next;
            empty <= empty_next;
            if (rd_fire)
                rd_data <= mem[rd_bin[ADDR_WIDTH-1:0]];
        end
    end

    always_comb begin
        empty_next = (rd_gray_next == wr_gray_sync2);
    end

    // Cross only Gray-coded pointers; use two synchronizer stages per domain.
    always_ff @(posedge wr_clk or negedge wr_rst_n) begin
        if (!wr_rst_n) begin
            rd_gray_sync1 <= '0;
            rd_gray_sync2 <= '0;
        end else begin
            rd_gray_sync1 <= rd_gray;
            rd_gray_sync2 <= rd_gray_sync1;
        end
    end

    always_ff @(posedge rd_clk or negedge rd_rst_n) begin
        if (!rd_rst_n) begin
            wr_gray_sync1 <= '0;
            wr_gray_sync2 <= '0;
        end else begin
            wr_gray_sync1 <= wr_gray;
            wr_gray_sync2 <= wr_gray_sync1;
        end
    end

endmodule
