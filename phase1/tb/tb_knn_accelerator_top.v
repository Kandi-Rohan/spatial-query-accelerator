// Testbench for knn_accelerator_top, combining the five directed spec queries with the randomised stress run.
// The spec queries are kNN with k = 3, 5 (candidates reversed) and 1 (off-axis reference) and radius
// queries with r^2 = 10 and 10000, each with the exact expected points and m_last. The stress run sends
// 400 queries that randomise the reference point, coordinates, share of empty candidates, ties, mode,
// k (including 0, more than 125 and 255), r_squared (including 0 and DIST_MAX) and output backpressure.
// An independent reference model checks every streamed point and m_last, with a per-query timeout.
// Monitors fail the run on X values, and +seed=N selects the random stream.

`timescale 1ns/1ps

module tb_knn_accelerator_top;

    localparam N = 125, COORD_W = 16, DIST_W = 36, IDX_W = 8, K_W = 8;
    localparam [DIST_W-1:0] DIST_MAX = {DIST_W{1'b1}};
    localparam N_QUERIES = 400;
    localparam TIMEOUT   = 20000;

    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg                       start = 0, mode = 0, in_valid = 0, in_empty = 0, m_ready = 1;
    reg  [K_W-1:0]            k = 0;
    reg  [DIST_W-1:0]         r_squared = 0;
    reg  signed [COORD_W-1:0] ref_x = 0, ref_y = 0, ref_z = 0, in_x = 0, in_y = 0, in_z = 0;
    wire [3*COORD_W-1:0]      m_data;
    wire                      m_valid, m_last, done;

    knn_accelerator_top dut (
        .clk(clk), .rst_n(rst_n), .start(start), .mode(mode), .k(k), .r_squared(r_squared),
        .ref_x(ref_x), .ref_y(ref_y), .ref_z(ref_z),
        .in_valid(in_valid), .in_x(in_x), .in_y(in_y), .in_z(in_z), .in_empty(in_empty),
        .m_data(m_data), .m_valid(m_valid), .m_ready(m_ready), .m_last(m_last), .done(done)
    );

    integer seed = 20261016;
    initial if ($value$plusargs("seed=%d", seed)) $display("seed override: %0d", seed);   // +seed=N
    integer q, i, j, errors = 0, qerr, n_exp, n_got, n_real, worst_lat, tc;
    integer n_knn = 0, n_rad = 0, n_bp = 0, x_err = 0, e0;

    reg signed [COORD_W-1:0] cx [0:N-1];
    reg signed [COORD_W-1:0] cy [0:N-1];
    reg signed [COORD_W-1:0] cz [0:N-1];
    reg                      ce [0:N-1];
    reg [63:0]               cd [0:N-1];
    integer                  order [0:N-1];
    reg [3*COORD_W-1:0]      exp_data [0:N-1];
    reg [3*COORD_W-1:0]      got_data [0:300];
    reg                      got_last [0:300];
    reg                      bp_on;

    // output capture
    always @(posedge clk) if (rst_n && m_valid && m_ready) begin
        if (n_got <= 300) begin got_data[n_got] = m_data; got_last[n_got] = m_last; end
        n_got = n_got + 1;
    end
    // random backpressure
    always @(negedge clk) m_ready = bp_on ? ($unsigned($random(seed)) % 3 != 0) : 1'b1;

    function [63:0] sqd;
        input signed [16:0] d;
        begin
            sqd = d * d;
        end
    endfunction

    function signed [15:0] rnd16;
        input integer span;          // 0 = full range
        begin
            if (span == 0) rnd16 = $random(seed);
            else           rnd16 = ($random(seed) % span);
        end
    endfunction

    task make_query;
        integer span, pct_empty, tie_mode, t, a, b;
        begin
            case ($unsigned($random(seed)) % 4)
                0: span = 0;        // full 16-bit range
                1: span = 30000;
                2: span = 300;
                default: span = 8;  // tiny range -> many equal distances
            endcase
            pct_empty = (($unsigned($random(seed)) % 3) == 0) ? 0 : ($unsigned($random(seed)) % 101);
            ref_x = rnd16(span); ref_y = rnd16(span); ref_z = rnd16(span);
            n_real = 0;
            for (i = 0; i < N; i = i + 1) begin
                cx[i] = rnd16(span); cy[i] = rnd16(span); cz[i] = rnd16(span);
                ce[i] = (($unsigned($random(seed)) % 100) < pct_empty);
                if (ce[i]) cd[i] = DIST_MAX;
                else begin
                    cd[i] = sqd($signed({ref_x[15], ref_x}) - $signed({cx[i][15], cx[i]})) +
                            sqd($signed({ref_y[15], ref_y}) - $signed({cy[i][15], cy[i]})) +
                            sqd($signed({ref_z[15], ref_z}) - $signed({cz[i][15], cz[i]}));
                    n_real = n_real + 1;
                end
            end
            mode = $random(seed);
            case ($unsigned($random(seed)) % 6)
                0: k = 0;
                1: k = 1;
                2: k = 125;
                3: k = 126 + ($unsigned($random(seed)) % 130);   // 126..255
                default: k = 1 + ($unsigned($random(seed)) % 125);
            endcase
            // radius threshold: around a real candidate's distance, or an edge value
            t = $unsigned($random(seed)) % N;
            case ($unsigned($random(seed)) % 6)
                0: r_squared = 0;
                1: r_squared = DIST_MAX - 1;
                2: r_squared = DIST_MAX;
                default: r_squared = (cd[t] == DIST_MAX) ? 36'd5000 : cd[t][35:0];
            endcase
            bp_on = $random(seed);
        end
    endtask

    task build_expected;
        integer tmp, kk;
        begin
            for (i = 0; i < N; i = i + 1) order[i] = i;
            // insertion sort by (dist, index)
            for (i = 1; i < N; i = i + 1) begin
                tmp = order[i]; j = i - 1;
                while (j >= 0 && (cd[order[j]] > cd[tmp])) begin order[j+1] = order[j]; j = j - 1; end
                order[j+1] = tmp;
            end
            n_exp = 0;
            if (mode == 1'b0) begin
                kk = (k > N) ? N : k;
                if (kk > n_real) kk = n_real;
                for (i = 0; i < kk; i = i + 1) begin
                    exp_data[n_exp] = {cx[order[i]], cy[order[i]], cz[order[i]]}; n_exp = n_exp + 1;
                end
            end else begin
                for (i = 0; i < N; i = i + 1)
                    if (!ce[i] && cd[i] <= r_squared) begin
                        exp_data[n_exp] = {cx[i], cy[i], cz[i]}; n_exp = n_exp + 1;
                    end
            end
        end
    endtask

    task run_query;
        begin
            n_got = 0;
            @(negedge clk); start = 1;
            @(negedge clk); start = 0;
            for (i = 0; i < N; i = i + 1) begin
                @(negedge clk);
                in_valid = 1; in_x = cx[i]; in_y = cy[i]; in_z = cz[i]; in_empty = ce[i];
            end
            @(negedge clk); in_valid = 0; in_empty = 0;
            tc = 0;
            while (!done && tc < TIMEOUT) begin @(posedge clk); tc = tc + 1; end
            @(posedge clk);
        end
    endtask

    // Compare the captured stream with exp_data[0..n_exp-1]; returns 1 on any mismatch
    task check_stream;
        output integer err;
        begin
            err = 0;
            if (tc >= TIMEOUT) begin
                err = 1;
                if (errors < 12) $display("[FAIL] %s k=%0d: TIMEOUT (%0d beats so far, expected %0d)",
                                          mode ? "radius" : "kNN", k, n_got, n_exp);
                // recover: reset the DUT so later queries are independent
                rst_n = 0; repeat (3) @(posedge clk); @(negedge clk) rst_n = 1; repeat (2) @(posedge clk);
            end else if (n_got != n_exp) begin
                err = 1;
                if (errors < 12) $display("[FAIL] %s k=%0d r2=%0d real=%0d: got %0d beats, expected %0d",
                                          mode ? "radius" : "kNN", k, r_squared, n_real, n_got, n_exp);
            end else begin
                for (i = 0; i < n_exp; i = i + 1)
                    if (got_data[i] !== exp_data[i] || got_last[i] !== (i == n_exp - 1)) err = 1;
                if (err && errors < 12) $display("[FAIL] %s k=%0d: data or m_last mismatch", mode ? "radius" : "kNN", k);
            end
        end
    endtask

    // Directed spec query: candidates (x0 + step*i, 0, 0), all real; expected points (first + j, 0, 0)
    task spec_query;
        input integer tag, x0, step, md, kk, r2, rx, ry, rz, n_want, first;
        input [8*44-1:0] name;
        begin
            bp_on = 0; mode = md; k = kk; r_squared = r2;
            ref_x = rx; ref_y = ry; ref_z = rz;
            n_real = N;
            for (i = 0; i < N; i = i + 1) begin
                cx[i] = x0 + step * i; cy[i] = 0; cz[i] = 0; ce[i] = 0;
                cd[i] = sqd(rx - cx[i]) + sqd(ry) + sqd(rz);
            end
            build_expected;
            run_query;
            check_stream(qerr);
            // the hand-written expectation must agree with the model as well
            if (n_exp != n_want) qerr = 1;
            for (j = 0; j < n_want && j < n_exp; j = j + 1)
                if (exp_data[j] !== {first[15:0] + j[15:0], 16'd0, 16'd0}) qerr = 1;
            if (qerr) begin $display("[FAIL] Spec test %0d: %0s", tag, name); errors = errors + 1; end
            else $display("[PASS] Spec test %0d: %0s", tag, name);
        end
    endtask

    initial begin
        repeat (4) @(posedge clk);
        @(negedge clk) rst_n = 1;
        repeat (2) @(posedge clk);
        worst_lat = 0;

        // ================= directed spec queries =================
        spec_query(1, 1,    1, 0, 3, 0,     0,  0,  0, 3,   1,  "kNN k=3, ref (0,0,0)");
        spec_query(2, N,   -1, 0, 5, 0,     0,  0,  0, 5,   1,  "kNN k=5, candidates reversed");
        spec_query(3, 1,    1, 1, 0, 10,    0,  0,  0, 3,   1,  "radius r^2=10");
        spec_query(4, 1,    1, 1, 0, 10000, 0,  0,  0, 100, 1,  "radius r^2=10000");
        spec_query(5, 0,    1, 0, 1, 0,     50, 50, 50, 1,  50, "kNN k=1, ref (50,50,50)");

        // ================= randomised stress run =================
        e0 = errors;
        for (q = 0; q < N_QUERIES; q = q + 1) begin
            make_query;
            build_expected;
            run_query;
            if (mode) n_rad = n_rad + 1; else n_knn = n_knn + 1;
            if (bp_on) n_bp = n_bp + 1;
            if (tc > worst_lat) worst_lat = tc;
            check_stream(qerr);
            errors = errors + qerr;
        end
        if (errors == e0) $display("[PASS] Stress: %0d random queries match the reference model", N_QUERIES);

        $display("queries: %0d (kNN %0d, radius %0d, with backpressure %0d), worst done latency after feed %0d cycles",
                 N_QUERIES, n_knn, n_rad, n_bp, worst_lat);
        if (errors == 0 && x_err == 0) $display("ALL KNN ACCELERATOR TESTS PASSED!");
        else                           $display("KNN ACCELERATOR TESTS FAILED: %0d queries wrong, %0d X errors", errors, x_err);
        $finish;
    end

    // X checks
    always @(posedge clk) if (rst_n) begin
        if (^{m_valid, done} === 1'bx || (m_valid && ^{m_data, m_last} === 1'bx)) begin
            if (x_err < 5) $display("[ERROR] %0t: X on a valid output", $time);
            x_err = x_err + 1;
        end
    end

endmodule
