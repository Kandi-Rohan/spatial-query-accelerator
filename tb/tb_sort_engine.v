// Testbench for sort_engine, combining the seven directed spec cases with the randomised stress run.
// The spec cases are random distances, DIST_MAX entries, duplicates, already sorted, reverse sorted,
// a single known minimum and all empty. The stress run sorts 2,000 random arrays covering the full
// 36-bit range, heavy ties, sorted and reversed data and a random share of DIST_MAX entries, with a
// start pulse during some sorts that must be ignored. Every result must equal the indices ordered by
// (distance, index) from a reference sort, with one out_valid (and done) per sort and constant
// latency. Monitors fail the run on X values, and +seed=N selects the random stream.

`timescale 1ns/1ps

module tb_sort_engine;

    localparam N = 125, NPAD = 128, DIST_W = 36, IDX_W = 8;
    localparam [DIST_W-1:0] DIST_MAX = {DIST_W{1'b1}};
    localparam N_SORTS = 2000;

    reg clk = 0, rst_n = 0, in_valid = 0, start = 0;
    always #5 clk = ~clk;
    reg  [N*DIST_W-1:0] dist_all = 0;
    wire [N*IDX_W-1:0]  idx_out;
    wire                out_valid, done;

    sort_engine #(.N(N), .NPAD(NPAD), .DIST_W(DIST_W), .IDX_W(IDX_W), .DIST_MAX(DIST_MAX)) dut (
        .clk(clk), .rst_n(rst_n), .dist_all(dist_all), .in_valid(in_valid), .start(start),
        .idx_out(idx_out), .out_valid(out_valid), .done(done)
    );

    integer seed = 77, s, i, j, tmp, errors = 0, bad, n_ov, lat, lat_min = 1 << 30, lat_max = 0, x_err = 0;
    initial if ($value$plusargs("seed=%d", seed)) $display("seed override: %0d", seed);   // +seed=N
    reg [DIST_W-1:0] d [0:N-1];
    integer          ord [0:N-1];
    time             t0;

    // Every out_valid must come with done
    always @(posedge clk) if (out_valid) begin
        n_ov = n_ov + 1;
        if (!done) begin $display("[ERROR] out_valid without done"); errors = errors + 1; end
    end

    // Reference: stable insertion sort of d[], ties ordered by index
    task check_result;
        input integer tag;
        begin
            for (i = 0; i < N; i = i + 1) ord[i] = i;
            for (i = 1; i < N; i = i + 1) begin
                tmp = ord[i]; j = i - 1;
                while (j >= 0 && d[ord[j]] > d[tmp]) begin ord[j+1] = ord[j]; j = j - 1; end
                ord[j+1] = tmp;
            end
            bad = 0;
            for (i = 0; i < N; i = i + 1)
                if (idx_out[i*IDX_W +: IDX_W] !== ord[i]) bad = bad + 1;
            if (bad) begin
                if (errors < 8) $display("[ERROR] sort %0d: %0d positions wrong (pos0 got %0d exp %0d)",
                                         tag, bad, idx_out[0 +: IDX_W], ord[0]);
                errors = errors + 1;
            end
        end
    endtask

    // One sort of d[]; restart = 1 pulses start again mid-sort with different data (must be ignored)
    task run_sort;
        input integer tag;
        input integer restart;
        begin
            for (i = 0; i < N; i = i + 1) dist_all[i*DIST_W +: DIST_W] = d[i];
            n_ov = 0;
            @(negedge clk); in_valid = 1; start = 1; t0 = $time;
            @(negedge clk); start = 0;
            if (restart) begin
                repeat (10) @(negedge clk);
                for (i = 0; i < N; i = i + 1) dist_all[i*DIST_W +: DIST_W] = 36'd0;
                start = 1; @(negedge clk); start = 0;
            end
            while (n_ov == 0) @(negedge clk);
            lat = ($time - t0) / 10;
            if (lat < lat_min) lat_min = lat;
            if (lat > lat_max) lat_max = lat;
            check_result(tag);
            in_valid = 0;
            repeat (2) @(negedge clk);
            if (n_ov != 1) begin $display("[ERROR] sort %0d: out_valid pulsed %0d times", tag, n_ov); errors = errors + 1; end
        end
    endtask

    task spec_case;
        input integer tag;
        input [8*40-1:0] name;
        integer e0;
        begin
            e0 = errors;
            run_sort(tag, 0);
            if (errors == e0) $display("[PASS] Spec test %0d: %0s", tag, name);
        end
    endtask

    task make_random_array;
        integer span, pe;
        begin
            span = $unsigned($random(seed)) % 4;
            pe   = (($unsigned($random(seed)) % 3) == 0) ? 0 : $unsigned($random(seed)) % 101;
            for (i = 0; i < N; i = i + 1) begin
                case (span)
                    0: d[i] = {$random(seed), $random(seed)};           // full 36-bit range
                    1: d[i] = $unsigned($random(seed)) % 1000000;
                    2: d[i] = $unsigned($random(seed)) % 4;              // heavy ties
                    default: d[i] = i;                                   // sorted / reversed below
                endcase
                if (span == 3 && $random(seed) % 2) d[i] = N - i;
                if (($unsigned($random(seed)) % 100) < pe) d[i] = DIST_MAX;
            end
        end
    endtask

    initial begin
        repeat (3) @(posedge clk);
        @(negedge clk) rst_n = 1;
        @(negedge clk);

        // ================= directed spec cases =================
        for (i = 0; i < N; i = i + 1) d[i] = $unsigned($random(seed));
        spec_case(1, "random distances");
        for (i = 0; i < N; i = i + 1) d[i] = (i < 10) ? DIST_MAX : $unsigned($random(seed));
        spec_case(2, "10 DIST_MAX entries sort last");
        for (i = 0; i < N; i = i + 1) d[i] = (i % 5) * 1000;
        spec_case(3, "duplicates, ties ordered by index");
        for (i = 0; i < N; i = i + 1) d[i] = i * 10;
        spec_case(4, "already sorted");
        for (i = 0; i < N; i = i + 1) d[i] = (N - i) * 10;
        spec_case(5, "reverse sorted");
        for (i = 0; i < N; i = i + 1) d[i] = $unsigned($random(seed)) % 1000000 + 10;
        d[60] = 1;
        spec_case(6, "single known minimum");
        if (idx_out[0 +: IDX_W] !== 8'd60) begin $display("[ERROR] Spec test 6: minimum (index 60) not first"); errors = errors + 1; end
        for (i = 0; i < N; i = i + 1) d[i] = DIST_MAX;
        spec_case(7, "all empty (DIST_MAX)");

        // ================= randomised stress run =================
        bad = errors;
        for (s = 0; s < N_SORTS; s = s + 1) begin
            make_random_array;
            run_sort(100 + s, (s % 7 == 3));               // start during a sort every 7th run
        end
        if (errors == bad) $display("[PASS] Stress: %0d random sorts match the reference, one out_valid each", N_SORTS);

        $display("[INFO] latency start->out_valid %0d..%0d cycles", lat_min, lat_max);
        if (lat_min != lat_max) begin $display("[ERROR] latency not constant"); errors = errors + 1; end
        if (errors == 0 && x_err == 0) $display("ALL SORT ENGINE TESTS PASSED!");
        else                           $display("SORT ENGINE TESTS FAILED with %0d errors", errors + x_err);
        $finish;
    end

    // X checks
    always @(posedge clk) if (rst_n) begin
        if (^{out_valid, done} === 1'bx || (out_valid && ^idx_out === 1'bx)) begin
            if (x_err < 5) $display("[ERROR] %0t: X on a valid output", $time);
            x_err = x_err + 1;
        end
    end

endmodule
