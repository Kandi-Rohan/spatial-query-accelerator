// Testbench for radius_engine. It applies sets of distances, including empty candidates, against
// several thresholds (0, DIST_MAX - 1 and 100). For each threshold it compares pass_vec with the
// expected bits computed in the testbench. It also checks that out_valid pulses once and that done
// is asserted. Each check prints PASS or an error.

`timescale 1ns / 1ps

module tb_radius_engine;

    // Parameters

    parameter N = 125;
    parameter DIST_W = 36;
    parameter CLK_PERIOD = 10;

    localparam [DIST_W-1:0] DIST_MAX = {DIST_W{1'b1}};

    // DUT inputs

    reg clk;
    reg rst_n;

    reg [N*DIST_W-1:0] dist_all;
    reg in_valid;
    reg [DIST_W-1:0] r_squared;
    reg start;

    // DUT outputs

    wire [N-1:0] pass_vec;
    wire out_valid;
    wire done;

    // Testbench variables

    integer i;
    integer errors;

    reg [N-1:0] expected_vec;

    // Instantiate Radius Engine

    radius_engine #(
        .N(N),
        .DIST_W(DIST_W)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .dist_all(dist_all),
        .in_valid(in_valid),
        .r_squared(r_squared),
        .start(start),
        .pass_vec(pass_vec),
        .out_valid(out_valid),
        .done(done)
    );

    // Clock generation

    initial begin
        clk = 1'b0;

        forever #(CLK_PERIOD / 2) clk = ~clk;
    end

    // Test task

    task run_test;
        input [DIST_W-1:0] threshold;

        integer k;

        begin

            // Set radius threshold

            r_squared = threshold;

            // Calculate expected pass vector

            expected_vec = {N{1'b0}};

            for (k = 0; k < N; k = k + 1) begin

                if (dist_all[k*DIST_W +: DIST_W] <= threshold)
                    expected_vec[k] = 1'b1;
                else
                    expected_vec[k] = 1'b0;

            end

            // Apply start and in_valid

            @(negedge clk);

            in_valid = 1'b1;
            start    = 1'b1;

            // Radius Engine processes the request

            @(posedge clk);

            #1;

            // Check out_valid

            if (out_valid !== 1'b1) begin

                $display("ERROR: out_valid was not asserted.");
                errors = errors + 1;

            end
            else begin

                $display("PASS: out_valid asserted.");

            end

            // Check pass_vec

            if (pass_vec !== expected_vec) begin

                $display("ERROR: pass_vec mismatch.");
                $display("Expected = %h", expected_vec);
                $display("Got      = %h", pass_vec);

                errors = errors + 1;

            end
            else begin

                $display("PASS: threshold = %0d, pass_vec correct.",
                         threshold);

            end

            // Check done

            if (done !== 1'b1) begin

                $display("ERROR: done was not asserted.");
                errors = errors + 1;

            end
            else begin

                $display("PASS: done asserted.");

            end

            // Remove start and in_valid

            @(negedge clk);

            start    = 1'b0;
            in_valid = 1'b0;

            // Check that out_valid returns low

            @(posedge clk);

            #1;

            if (out_valid !== 1'b0) begin

                $display("ERROR: out_valid did not return low.");
                errors = errors + 1;

            end
            else begin

                $display("PASS: out_valid returned low.");

            end

        end

    endtask

    // Main test sequence

    initial begin

        // Initial values

        errors = 0;

        rst_n = 1'b0;

        in_valid = 1'b0;
        start = 1'b0;

        r_squared = {DIST_W{1'b0}};

        dist_all = {(N*DIST_W){1'b0}};

        expected_vec = {N{1'b0}};

        // Reset

        $display("");
        $display("======================================");
        $display("RESET TEST");
        $display("======================================");

        repeat (2) @(posedge clk);

        #1;

        if (pass_vec !== {N{1'b0}}) begin

            $display("ERROR: pass_vec not zero after reset.");
            errors = errors + 1;

        end
        else begin

            $display("PASS: pass_vec reset correctly.");

        end

        if (out_valid !== 1'b0) begin

            $display("ERROR: out_valid not zero after reset.");
            errors = errors + 1;

        end
        else begin

            $display("PASS: out_valid reset correctly.");

        end

        if (done !== 1'b0) begin

            $display("ERROR: done not zero after reset.");
            errors = errors + 1;

        end
        else begin

            $display("PASS: done reset correctly.");

        end

        rst_n = 1'b1;

        // TEST 1: mixed distances

        $display("");
        $display("======================================");
        $display("TEST 1: MIXED DISTANCES");
        $display("======================================");

        // First make every candidate empty.
        for (i = 0; i < N; i = i + 1) begin

            dist_all[i*DIST_W +: DIST_W] = DIST_MAX;

        end

        // Candidate distances.
        dist_all[0*DIST_W +: DIST_W] = 25;
        dist_all[1*DIST_W +: DIST_W] = 150;
        dist_all[2*DIST_W +: DIST_W] = 90;
        dist_all[3*DIST_W +: DIST_W] = 100;
        dist_all[4*DIST_W +: DIST_W] = 250;
        dist_all[5*DIST_W +: DIST_W] = 64;
        dist_all[6*DIST_W +: DIST_W] = 101;
        dist_all[7*DIST_W +: DIST_W] = 0;

        // Threshold 100: expected bits for candidates 0..7 are 1,0,1,1,0,1,0,1; empty candidates give 0

        run_test(36'd100);

        // TEST 2: r_squared = 0

        $display("");
        $display("======================================");
        $display("TEST 2: ZERO RADIUS");
        $display("======================================");

        // Make everything empty first.
        for (i = 0; i < N; i = i + 1) begin

            dist_all[i*DIST_W +: DIST_W] = DIST_MAX;

        end

        dist_all[0*DIST_W +: DIST_W] = 0;
        dist_all[1*DIST_W +: DIST_W] = 1;
        dist_all[2*DIST_W +: DIST_W] = 0;
        dist_all[3*DIST_W +: DIST_W] = 5;

        // Only exact zero distances should pass.

        run_test(36'd0);

        // TEST 3: maximum threshold

        $display("");
        $display("======================================");
        $display("TEST 3: MAXIMUM THRESHOLD");
        $display("======================================");

        // Make everything empty.
        for (i = 0; i < N; i = i + 1) begin

            dist_all[i*DIST_W +: DIST_W] = DIST_MAX;

        end

        // Valid candidates.
        dist_all[0*DIST_W +: DIST_W] = 0;
        dist_all[1*DIST_W +: DIST_W] = 1;
        dist_all[2*DIST_W +: DIST_W] = 500;
        dist_all[3*DIST_W +: DIST_W] = 10000;
        dist_all[4*DIST_W +: DIST_W] = 36'd1000000;

        // DIST_MAX - 1 lets every non-empty candidate pass, while DIST_MAX itself fails

        run_test(DIST_MAX - 1'b1);

        // TEST 4: boundary test

        $display("");
        $display("======================================");
        $display("TEST 4: BOUNDARY CONDITION");
        $display("======================================");

        // Make everything empty.
        for (i = 0; i < N; i = i + 1) begin

            dist_all[i*DIST_W +: DIST_W] = DIST_MAX;

        end

        // Three key values around r_squared = 100: 99 and 100 pass (<=), 101 fails

        dist_all[0*DIST_W +: DIST_W] = 99;
        dist_all[1*DIST_W +: DIST_W] = 100;
        dist_all[2*DIST_W +: DIST_W] = 101;

        run_test(36'd100);

        // FINAL RESULT

        $display("");
        $display("======================================");

        if (errors == 0) begin

            $display("ALL RADIUS ENGINE TESTS PASSED");

        end
        else begin

            $display("RADIUS ENGINE TESTS FAILED: %0d errors",
                     errors);

        end

        $display("======================================");
        $display("");

        $finish;

    end

endmodule
