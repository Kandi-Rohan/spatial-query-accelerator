// Testbench for buffer_b_radius. It checks that valid rises after load_en and that a 125-bit
// vector is stored and read back correctly. It also checks that the stored vector stays unchanged
// until the next load. All-zero and all-one vectors are tested as edge cases. Each check prints
// PASS or an error.

`timescale 1ns / 1ps

module tb_buffer_b_radius;

    parameter N = 125;
    parameter ENTRY_W = 1;
    parameter CLK_PERIOD = 10;

    reg clk;
    reg rst_n;

    reg load_en;
    reg [N-1:0] vec_in;

    wire valid;
    wire [N-1:0] vec_all;

    integer errors;
    integer i;

    reg [N-1:0] expected_vec;

    // DUT

    buffer_b_radius #(
        .N(N),
        .ENTRY_W(ENTRY_W)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .load_en(load_en),
        .vec_in(vec_in),
        .valid(valid),
        .vec_all(vec_all)
    );

    // Clock

    initial begin
        clk = 1'b0;

        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    // Test

    initial begin

        errors = 0;

        rst_n = 1'b0;
        load_en = 1'b0;
        vec_in = {N{1'b0}};
        expected_vec = {N{1'b0}};

        // Reset test

        repeat (2) @(posedge clk);

        #1;

        if (valid !== 1'b0) begin
            $display("ERROR: valid should be 0 after reset.");
            errors = errors + 1;
        end

        if (vec_all !== {N{1'b0}}) begin
            $display("ERROR: vec_all should be 0 after reset.");
            errors = errors + 1;
        end

        rst_n = 1'b1;

        // TEST 1: alternating pattern

        for (i = 0; i < N; i = i + 1) begin
            if (i % 2 == 0)
                vec_in[i] = 1'b1;
            else
                vec_in[i] = 1'b0;
        end

        expected_vec = vec_in;

        @(negedge clk);

        load_en = 1'b1;

        @(posedge clk);

        #1;

        load_en = 1'b0;

        // Check valid.
        if (valid !== 1'b1) begin
            $display("ERROR: valid was not asserted after load_en.");
            errors = errors + 1;
        end
        else begin
            $display("PASS: valid asserted after load.");
        end

        // Check entire vector.
        if (vec_all !== expected_vec) begin
            $display("ERROR: vec_all does not match vec_in.");
            $display("Expected = %h", expected_vec);
            $display("Got      = %h", vec_all);
            errors = errors + 1;
        end
        else begin
            $display("PASS: 125-bit vector stored correctly.");
        end

        // TEST 2: data stays valid without another load

        @(posedge clk);

        #1;

        if (vec_all !== expected_vec) begin
            $display("ERROR: vec_all changed without load_en.");
            errors = errors + 1;
        end
        else begin
            $display("PASS: stored vector remains unchanged.");
        end

        // TEST 3: all zeros

        vec_in = {N{1'b0}};
        expected_vec = vec_in;

        @(negedge clk);

        load_en = 1'b1;

        @(posedge clk);

        #1;

        load_en = 1'b0;

        if (valid !== 1'b1) begin
            $display("ERROR: valid not asserted for zero vector.");
            errors = errors + 1;
        end

        if (vec_all !== expected_vec) begin
            $display("ERROR: zero vector stored incorrectly.");
            errors = errors + 1;
        end
        else begin
            $display("PASS: all-zero vector stored correctly.");
        end

        // TEST 4: all ones

        vec_in = {N{1'b1}};
        expected_vec = vec_in;

        @(negedge clk);

        load_en = 1'b1;

        @(posedge clk);

        #1;

        load_en = 1'b0;

        if (valid !== 1'b1) begin
            $display("ERROR: valid not asserted for all-one vector.");
            errors = errors + 1;
        end

        if (vec_all !== expected_vec) begin
            $display("ERROR: all-one vector stored incorrectly.");
            errors = errors + 1;
        end
        else begin
            $display("PASS: all-one vector stored correctly.");
        end

        // Final result

        if (errors == 0) begin
            $display("\n======================================");
            $display("ALL RADIUS BUFFER TESTS PASSED");
            $display("======================================");
        end
        else begin
            $display("\n======================================");
            $display("RADIUS BUFFER TESTS FAILED: %0d errors",
                     errors);
            $display("======================================");
        end

        $finish;

    end

endmodule
