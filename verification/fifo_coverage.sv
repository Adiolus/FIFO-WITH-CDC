package fifo_coverage_pkg;
    class fifo_coverage #(int DEPTH=16);
        covergroup traffic with function sample(int level,bit full,bit empty,bit coincident,int ratio);
            option.per_instance=1;
            occupancy: coverpoint level {
                bins empty_bin={0}; bins one={1}; bins interior={[2:DEPTH-2]};
                bins one_free={DEPTH-1}; bins full_bin={DEPTH};
                illegal_bins outside_capacity=default;
            }
            full_flag: coverpoint full;
            empty_flag: coverpoint empty;
            clock_ratio: coverpoint ratio {
                bins writer_fast={0}; bins reader_fast={1}; bins equal_rate={2}; bins drift={3};
            }
            // Both requests sampled on coincident rising edges, measured
            // against true pre-edge occupancy from the reference queue.
            boundary_requests: coverpoint level iff (coincident) {
                bins at_empty={0}; bins at_full={DEPTH};
            }
        endgroup
        function new(); traffic=new(); endfunction
        function void sample(int level,bit full,bit empty,bit coincident,int ratio);
            traffic.sample(level,full,empty,coincident,ratio);
        endfunction
    endclass
endpackage
