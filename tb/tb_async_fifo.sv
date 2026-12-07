`timescale 1ns/1ps
module tb_async_fifo #(parameter int DATA_WIDTH=8, ADDR_WIDTH=4);
    localparam int DEPTH=1<<ADDR_WIDTH;
    typedef logic [DATA_WIDTH-1:0] word_t;
    typedef struct packed {logic write_req, read_req; word_t data;} transaction_t;
    typedef struct packed {
        logic w_edge, r_edge, put, take;
        word_t data;
    } observation_t;

    logic wr_clk=0, rd_clk=0, wr_reset_n=1, rd_reset_n=1, wr_en, rd_en;
    word_t wr_data, rd_data;
    logic full, empty, almost_full, almost_empty;
    async_fifo_core #(.DATA_WIDTH(DATA_WIDTH),.ADDR_WIDTH(ADDR_WIDTH)) dut(.*);

    int seed, ratio, checks, errors, written, received, flushed;
    bit data_error, capacity_error, empty_error;
    int blocked_w, blocked_r, both_full, both_empty;
    int w_half, r_half, w_left, r_left;
    int unsigned rng, clock_rng;
    bit short_run, passed;
    word_t queue[$];
`ifdef QUESTA_COVERAGE
    fifo_coverage_pkg::fifo_coverage #(DEPTH) coverage_i=new();
`endif

    function automatic int unsigned advance(int unsigned x);
        x ^= x<<13; x ^= x>>17; return x ^ (x<<5);
    endfunction
    // Generator: deterministic independent traffic and clock PRNG streams.
    function automatic transaction_t generate_tx();
        transaction_t tr;
        rng=advance(rng);
        tr.write_req=|rng[1:0]; tr.read_req=|rng[3:2];
        tr.data=word_t'(rng>>8);
        return tr;
    endfunction
    task automatic drive(transaction_t tr);
        wr_en=tr.write_req; rd_en=tr.read_req; wr_data=tr.data;
    endtask

    // Monitor samples public handshakes BEFORE either coincident clock rises.
    function automatic observation_t observe(bit we, bit re);
        observation_t o;
        o.w_edge=we; o.r_edge=re; o.put=wr_reset_n && rd_reset_n && we && wr_en && !full;
        o.take=wr_reset_n && rd_reset_n && re && rd_en && !empty; o.data=wr_data;
        return o;
    endfunction
    task automatic verify(logic condition, string tag);
        checks++;
        if (condition !== 1'b1) begin
            if (errors < 8) $display("CHECK %s seed=%0d ratio=%0d t=%0t",tag,seed,ratio,$time);
            errors++;
        end
    endtask

    // Compare the registered read result after NBA. Pop the oldest word
    // before appending a coincident write, using the pre-edge observations.
    task automatic score(observation_t o);
        word_t expected;
        if (o.put) begin
            if (queue.size()>=DEPTH) capacity_error=1;
            verify(queue.size()<DEPTH,"SCORE_CAPACITY");
        end
        if (o.take) begin
            if (queue.size()==0) empty_error=1;
            verify(queue.size()>0,"SCORE_EMPTY");
            if (queue.size()>0) begin
                expected=queue.pop_front();
                if (rd_data !== expected) data_error=1;
                verify(rd_data===expected,"SCORE_DATA");
            end
            received++;
        end
        if (o.put) begin
            queue.push_back(o.data); written++;
        end
    endtask

    // One ns of simulated time. Stimulus settles before the clocks change.
    task automatic step(transaction_t tr);
        bit wt, rt;
        observation_t o;
        drive(tr);
        #999ps;
        w_left--; r_left--; wt=w_left==0; rt=r_left==0;
        o=observe(wt && !wr_clk,rt && !rd_clk);
        if (wr_reset_n && rd_reset_n && o.w_edge && wr_en && full) blocked_w++;
        if (wr_reset_n && rd_reset_n && o.r_edge && rd_en && empty) blocked_r++;
        if (wr_reset_n && rd_reset_n && o.w_edge && o.r_edge && wr_en && rd_en) begin
            if (queue.size()==DEPTH && full && !empty) both_full++;
            if (queue.size()==0 && empty && !full) both_empty++;
        end
`ifdef QUESTA_COVERAGE
        if ((o.w_edge || o.r_edge) && wr_reset_n && rd_reset_n)
            coverage_i.sample(queue.size(),full,empty,o.w_edge && o.r_edge && wr_en && rd_en,ratio);
`endif
        if (wt) begin wr_clk=~wr_clk; w_left=w_half; end
        if (rt) begin
            rd_clk=~rd_clk;
            if (ratio==3) begin clock_rng=advance(clock_rng); r_left=2+int'(clock_rng%4); end
            else r_left=r_half;
        end
        #1ps;
        score(o);
    endtask
    task automatic fixed_drive(bit w, bit r, int ticks);
        transaction_t tr;
        repeat(ticks) begin tr=generate_tx(); tr.write_req=w; tr.read_req=r; step(tr); end
    endtask
    task automatic flush_fifo(bit from_writer);
        if (from_writer) wr_reset_n=0; else rd_reset_n=0;
        flushed+=queue.size(); queue.delete();
        fixed_drive(1,1,16);
        verify(full && empty,"RESET_BLOCK");
        if (from_writer) wr_reset_n=1; else rd_reset_n=1;
        fixed_drive(1,1,20);
    endtask

    initial begin
        int start_reads, timeout_ticks;
        transaction_t tr;
        if (!$value$plusargs("SEED=%d",seed)) seed=1;
        if (!$value$plusargs("RATIO=%d",ratio)) ratio=2;
        short_run=$test$plusargs("SHORT");
        rng=seed==0 ? 1 : seed; clock_rng=rng ^ 32'habc01234;
        case (ratio)
            0: begin w_half=2; r_half=6; end
            1: begin w_half=6; r_half=2; end
            2: begin w_half=3; r_half=3; end
            3: begin w_half=3; r_half=4; end
            default: $fatal(1,"unknown ratio");
        endcase
        w_left=w_half; r_left=r_half;
        #1ps; wr_reset_n=0; rd_reset_n=0;
        fixed_drive(1,1,24); wr_reset_n=1; rd_reset_n=1;
        fixed_drive(0,1,64); verify(empty && almost_empty,"EMPTY");
        fixed_drive(1,0,DEPTH*16+64); verify(full && almost_full && queue.size()==DEPTH,"FULL");
        fixed_drive(1,1,24); // simultaneous requests starting at full
        fixed_drive(0,1,DEPTH*16+64); verify(empty && queue.size()==0,"DRAIN");
        fixed_drive(1,1,24); // simultaneous requests starting at empty
        fixed_drive(1,0,64); flush_fifo(1);
        fixed_drive(1,0,64); flush_fifo(0);
        start_reads=received; timeout_ticks=0;
        do begin
            tr=generate_tx(); step(tr); timeout_ticks++;
        end while (short_run ? timeout_ticks < 5000 :
                   received-start_reads < 100000 && timeout_ticks < 5000000);
        if (!short_run) verify(received-start_reads>=100000,"SOAK_TIMEOUT");
        fixed_drive(0,1,DEPTH*24+128);
        verify(empty && queue.size()==0,"FINAL_DRAIN");
        verify(written==received+flushed,"CONSERVATION");
        verify(blocked_w>0 && blocked_r>0,"BLOCKED_REQUESTS");
        if (ratio==2) verify(both_full>0 && both_empty>0,"SIMULTANEOUS_BOUNDARIES");
        $display("SCORE data=%0d capacity=%0d underflow=%0d",data_error,capacity_error,empty_error);
        $display("SUMMARY seed=%0d ratio=%0d writes=%0d reads=%0d flushed=%0d checks=%0d errors=%0d",
                 seed,ratio,written,received,flushed,checks,errors);
`ifdef FIFO_SVA
        dut.checker_i.report();
        if (dut.checker_i.failed!=0) $fatal(1,"SVA FAIL seed=%0d ratio=%0d",seed,ratio);
`endif
        if (errors!=0) $fatal(1,"TB FAIL seed=%0d ratio=%0d",seed,ratio);
        passed=1;
        $display("PASS seed=%0d ratio=%0d",seed,ratio);
        $finish;
    end
endmodule
