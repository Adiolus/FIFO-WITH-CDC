`timescale 1ns/1ps

module tb_async_fifo;

    localparam int DATA_WIDTH = 8;
    localparam int DEPTH = 16;

    logic wr_clk = 1'b0;
    logic rd_clk = 1'b0;
    logic rst_n = 1'b0;

    logic wr_en;
    logic [DATA_WIDTH-1:0] wr_data;
    logic full;

    logic rd_en;
    logic [DATA_WIDTH-1:0] rd_data;
    logic empty;

    int unsigned accepted_writes = 0;
    int unsigned accepted_reads  = 0;
    int unsigned rejected_writes = 0;
    int unsigned rejected_reads  = 0;
    int unsigned errors = 0;

    byte unsigned expected_q[$];

    async_fifo #(
        .DATA_WIDTH(DATA_WIDTH),
        .DEPTH(DEPTH)
    ) dut (
        .wr_clk(wr_clk),
        .rd_clk(rd_clk),
        .rst_n(rst_n),
        .wr_en(wr_en),
        .wr_data(wr_data),
        .full(full),
        .rd_en(rd_en),
        .rd_data(rd_data),
        .empty(empty)
    );

    // Deliberately unrelated clock periods.
    always #5.0 wr_clk = ~wr_clk;   // 100 MHz
    always #7.0 rd_clk = ~rd_clk;   // ~71.4 MHz

    // Reference queue: enqueue only accepted writes.
    always @(posedge wr_clk) begin
        if (rst_n && dut.core.wr_rst_n) begin
            if (wr_en && !full) begin
                expected_q.push_back(wr_data);
                accepted_writes++;
            end else if (wr_en && full) begin
                rejected_writes++;
            end
        end
    end

    // Dequeue only accepted reads. Delay comparison slightly so the DUT's
    // nonblocking assignment to registered rd_data has taken effect.
    always @(posedge rd_clk) begin : read_scoreboard
        byte unsigned expected;
        if (rst_n && dut.core.rd_rst_n) begin
            if (rd_en && !empty) begin
                if (expected_q.size() == 0) begin
                    $error("Scoreboard underflow: DUT accepted a read with no expected data");
                    errors++;
                end else begin
                    expected = expected_q.pop_front();
                    accepted_reads++;
                    #1;
                    if (rd_data !== expected) begin
                        $error("DATA MISMATCH at %0t: expected 0x%02h, got 0x%02h",
                               $time, expected, rd_data);
                        errors++;
                    end
                end
            end else if (rd_en && empty) begin
                rejected_reads++;
            end
        end
    end

    task automatic write_word(input byte unsigned data);
        @(negedge wr_clk);
        wr_data = data;
        wr_en = 1'b1;
        @(negedge wr_clk);
        wr_en = 1'b0;
    endtask

    task automatic read_word();
        @(negedge rd_clk);
        rd_en = 1'b1;
        @(negedge rd_clk);
        rd_en = 1'b0;
    endtask

    task automatic wait_for_full();
        int cycles;
        cycles = 0;
        while (!full && cycles < 20) begin
            @(negedge wr_clk);
            cycles++;
        end
        if (!full) begin
            $error("Timed out waiting for full");
            errors++;
        end
    endtask

    task automatic wait_for_empty();
        int cycles;
        cycles = 0;
        while (!empty && cycles < 30) begin
            @(negedge rd_clk);
            cycles++;
        end
        if (!empty) begin
            $error("Timed out waiting for empty");
            errors++;
        end
    endtask

    initial begin : test_sequence
        int i;
        byte unsigned random_data;

        wr_en = 1'b0;
        wr_data = '0;
        rd_en = 1'b0;

        // Reset assertion and synchronized release.
        repeat (4) @(negedge wr_clk);
        rst_n = 1'b1;
        repeat (4) @(negedge wr_clk);
        repeat (4) @(negedge rd_clk);

        if (empty !== 1'b1) begin
            $error("FIFO should be empty after reset");
            errors++;
        end

        $display("[TEST] Read request while empty");
        read_word();
        wait_for_empty();

        $display("[TEST] Fill FIFO to capacity");
        for (i = 0; i < DEPTH; i++)
            write_word(byte'(8'h20 + i));
        wait_for_full();

        $display("[TEST] Attempt write while full");
        write_word(8'hEE);
        if (full !== 1'b1) begin
            $error("FIFO should remain full after rejected write");
            errors++;
        end

        $display("[TEST] Drain FIFO and check ordering");
        for (i = 0; i < DEPTH; i++)
            read_word();
        wait_for_empty();

        $display("[TEST] Pointer wraparound cycles");
        for (i = 0; i < 3*DEPTH; i++) begin
            write_word(byte'(i));
            read_word();
        end
        wait_for_empty();

        $display("[TEST] Random concurrent traffic");
        fork
            begin : random_writer
                int j;
                for (j = 0; j < 300; j++) begin
                    @(negedge wr_clk);
                    wr_en = ($urandom_range(0, 99) < 65);
                    random_data = $urandom;
                    wr_data = random_data;
                end
                @(negedge wr_clk);
                wr_en = 1'b0;
            end
            begin : random_reader
                int j;
                for (j = 0; j < 260; j++) begin
                    @(negedge rd_clk);
                    rd_en = ($urandom_range(0, 99) < 62);
                end
                @(negedge rd_clk);
                rd_en = 1'b0;
            end
        join

        // Drain remaining data. Synchronizer latency means wait until empty.
        repeat (8) @(negedge rd_clk);
        while (!empty)
            read_word();
        wait_for_empty();
        repeat (3) @(negedge rd_clk);

        $display("--------------------------------------------------");
        $display("Accepted writes : %0d", accepted_writes);
        $display("Accepted reads  : %0d", accepted_reads);
        $display("Rejected writes : %0d", rejected_writes);
        $display("Rejected reads  : %0d", rejected_reads);
        $display("Scoreboard errors: %0d", errors);
        $display("Remaining expected queue entries: %0d", expected_q.size());
        $display("--------------------------------------------------");

        if (errors != 0) begin
            $fatal(1, "TEST FAILED: %0d error(s)", errors);
        end
        if (expected_q.size() != 0) begin
            $fatal(1, "TEST FAILED: scoreboard queue not empty");
        end

        $display("TEST PASSED");
        $finish;
    end

    // Meaningful safety assertions: a blocked operation must not advance
    // its corresponding binary pointer. Disable during reset.
    property write_pointer_holds_when_full;
        @(posedge wr_clk) disable iff (!rst_n || !dut.core.wr_rst_n)
            (full && wr_en) |=> $stable(dut.core.wr_bin);
    endproperty
    assert property (write_pointer_holds_when_full)
        else $error("Write pointer advanced despite full");

    property read_pointer_holds_when_empty;
        @(posedge rd_clk) disable iff (!rst_n || !dut.core.rd_rst_n)
            (empty && rd_en) |=> $stable(dut.core.rd_bin);
    endproperty
    assert property (read_pointer_holds_when_empty)
        else $error("Read pointer advanced despite empty");

endmodule
