// Testbench for candidate_coord_buffer. It writes 125 known points and checks that full asserts
// only after the last write. It then reads every entry back by index, with a bounds check, and
// compares it with the written point. Finally it checks that load_start clears the buffer state.
// The run ends with an error count.

`timescale 1ns / 1ps

module tb_candidate_coord_buffer;

    // Parameters matching the candidate_coord_buffer module
    parameter N = 125;
    parameter COORD_W = 16;
    parameter POINT_W = 48;
    parameter IDX_W = 8;
    parameter CLK_PERIOD = 10;

    // Inputs
    reg clk;
    reg rst_n;
    reg load_start;
    reg wr_en;
    reg signed [COORD_W-1:0] wr_x;
    reg signed [COORD_W-1:0] wr_y;
    reg signed [COORD_W-1:0] wr_z;
    reg [IDX_W-1:0] rd_idx;
    reg rd_en;

    // Outputs
    wire [POINT_W-1:0] coord_out;
    wire coord_valid;
    wire full;

    // Instantiate the Unit Under Test (UUT)
    candidate_coord_buffer #(
        .N(N),
        .COORD_W(COORD_W),
        .POINT_W(POINT_W),
        .IDX_W(IDX_W)
    ) uut (
        .clk(clk),
        .rst_n(rst_n),
        .load_start(load_start),
        .wr_en(wr_en),
        .wr_x(wr_x),
        .wr_y(wr_y),
        .wr_z(wr_z),
        .rd_idx(rd_idx),
        .rd_en(rd_en),
        .coord_out(coord_out),
        .coord_valid(coord_valid),
        .full(full)
    );

    // Clock generation
    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    // Variables for test checking
    integer i;
    integer errors = 0;
    integer tc2_errors = 0;
    reg [15:0] exp_x, exp_y, exp_z;

    initial begin
        // Initialize Inputs
        rst_n = 0;
        load_start = 0;
        wr_en = 0;
        wr_x = 0;
        wr_y = 0;
        wr_z = 0;
        rd_idx = 0;
        rd_en = 0;
        errors = 0;

        // Wait for global reset
        #(CLK_PERIOD * 2);
        
        // De-assert reset
        rst_n = 1;
        #(CLK_PERIOD * 2);

        // Test Case 1: Sequential Write of 125 coordinates
        $display("--------------------------------------------------");
        $display("Running Test Case 1: Sequential Write to fill buffer");
        
        load_start = 1;
        #(CLK_PERIOD);
        load_start = 0;
        
        for (i = 0; i < N; i = i + 1) begin
            // Check full flag stays 0 during load
            if (full !== 1'b0) begin
                $display("[FAIL] Test Case 1: full went high early at index %0d", i);
                errors = errors + 1;
            end
            
            wr_en = 1;
            // Write distinct coordinate patterns: X = i, Y = -i, Z = i*10
            wr_x = i;
            wr_y = -i;
            wr_z = i * 10;
            #(CLK_PERIOD);
        end
        
        wr_en = 0;
        #(CLK_PERIOD);
        
        // After 125 writes, full should be 1
        if (full !== 1'b1) begin
            $display("[FAIL] Test Case 1: full signal is not 1 after 125 writes");
            errors = errors + 1;
        end else begin
            $display("[PASS] Test Case 1: Buffer successfully filled and 'full' flag asserted.");
        end

        #(CLK_PERIOD * 2);

        // Test Case 2: Reading back coordinates
        $display("--------------------------------------------------");
        $display("Running Test Case 2: Combinational Read and Bounds Checking");
        
        tc2_errors = 0;
        
        // Read the first 5 and last 5 elements to verify
        for (i = 0; i < N; i = i + 1) begin
            rd_en = 1;
            rd_idx = i;
            
            // Sequential read; wait for clock edge
            @(posedge clk);
            #1; 
            
            if (coord_valid !== 1'b1) begin
                $display("[FAIL] Test Case 2: coord_valid is 0 for valid index %0d", i);
                tc2_errors = tc2_errors + 1;
            end
            
            // Reconstruct expected 48-bit value
            exp_x = i;
            exp_y = -i;
            exp_z = i * 10;
            
            if (coord_out !== {exp_x, exp_y, exp_z}) begin
                $display("[FAIL] Test Case 2: coord_out mismatch at index %0d. Expected %x_%x_%x, Got %x", i, exp_x, exp_y, exp_z, coord_out);
                tc2_errors = tc2_errors + 1;
            end
        end
        
        // Check reading out of bounds (index 125 or greater should give 0)
        rd_idx = N + 5;
        @(posedge clk);
        #1;
        if (coord_valid !== 1'b0 || coord_out !== 48'd0) begin
            $display("[FAIL] Test Case 2: Out of bounds read did not output 0 or coord_valid was not 0");
            tc2_errors = tc2_errors + 1;
        end
        
        // Check disabled read (rd_en = 0 should give 0)
        rd_en = 0;
        rd_idx = 0;
        @(posedge clk);
        #1;
        if (coord_valid !== 1'b0 || coord_out !== 48'd0) begin
            $display("[FAIL] Test Case 2: Disabled read did not output 0 or coord_valid was not 0");
            tc2_errors = tc2_errors + 1;
        end
        
        if (tc2_errors == 0) $display("[PASS] Test Case 2: Read logic and bounds checking verified.");
        else errors = errors + tc2_errors;

        #(CLK_PERIOD * 4);
        
        // Test Case 3: Load Start (Clear) Behavior
        $display("--------------------------------------------------");
        $display("Running Test Case 3: load_start flush testing");
        
        load_start = 1;
        #(CLK_PERIOD);
        load_start = 0;
        #(CLK_PERIOD);
        
        if (full !== 1'b0) begin
            $display("[FAIL] Test Case 3: full flag did not clear after load_start");
            errors = errors + 1;
        end else begin
            $display("[PASS] Test Case 3: load_start correctly cleared state.");
        end

        // Finish simulation
        $display("--------------------------------------------------");
        if (errors == 0) begin
            $display("Simulation completed successfully with 0 ERRORS.");
        end else begin
            $display("Simulation completed with %0d ERRORS.", errors);
        end
        $finish;
    end

endmodule
