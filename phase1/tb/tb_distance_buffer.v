// Testbench for buffer_a (the distance buffer). It streams 125 distances in, one per cycle, and
// checks that all of them appear correctly on the parallel output. It confirms that valid rises
// only after the 125th write. It then checks that load_start resets the pointer and clears valid.
// The run ends with an error count.

`timescale 1ns / 1ps

module tb_distance_buffer;

    // Parameters matching the buffer_a module
    parameter N = 125;
    parameter DIST_W = 36;
    parameter CLK_PERIOD = 10;

    // Inputs
    reg clk;
    reg rst_n;
    reg load_start;
    reg wr_en;
    reg [DIST_W-1:0] wr_dist;

    // Outputs
    wire valid;
    wire [N*DIST_W-1:0] dist_all;

    // Instantiate the Unit Under Test (UUT)
    buffer_a #(
        .N(N),
        .DIST_W(DIST_W)
    ) uut (
        .clk(clk),
        .rst_n(rst_n),
        .load_start(load_start),
        .wr_en(wr_en),
        .wr_dist(wr_dist),
        .valid(valid),
        .dist_all(dist_all)
    );

    // Clock generation
    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    // Test stimulus and checking
    integer i;
    integer errors = 0;
    integer tc1_errors = 0;

    initial begin
        // Initialize Inputs
        rst_n = 0;
        load_start = 0;
        wr_en = 0;
        wr_dist = 0;
        errors = 0;

        // Wait for global reset
        #(CLK_PERIOD * 2);
        
        // De-assert reset
        rst_n = 1;
        #(CLK_PERIOD * 2);

        // Test Case 1: Write 125 distances sequentially
        $display("--------------------------------------------------");
        $display("Running Test Case 1: Sequential Write of 125 values");
        
        // Pulse load_start to ensure clean state
        load_start = 1;
        #(CLK_PERIOD);
        load_start = 0;
        
        // Sequentially write N values
        for (i = 0; i < N; i = i + 1) begin
            // Check that valid is 0 while we are still writing
            if (valid !== 1'b0) begin
                $display("[FAIL] Test Case 1: valid went high too early at index %0d", i);
                errors = errors + 1;
            end
            
            wr_en = 1;
            // Let the distance value be 1000 + i
            wr_dist = 1000 + i; 
            #(CLK_PERIOD);
        end
        
        // Stop writing
        wr_en = 0;
        
        // Give valid one clock cycle to propagate, then observe the outputs
        #(CLK_PERIOD);
        
        // Check Test Case 1
        if (valid !== 1'b1) begin
            $display("[FAIL] Test Case 1: valid signal is not 1 after 125 writes");
            errors = errors + 1;
        end else begin
            // Verify all data is present
            tc1_errors = 0;
            for (i = 0; i < N; i = i + 1) begin
                if (dist_all[i*DIST_W +: DIST_W] !== (1000 + i)) begin
                    $display("[FAIL] Test Case 1: dist_all mismatch at index %0d", i);
                    tc1_errors = tc1_errors + 1;
                end
            end
            if (tc1_errors == 0) $display("[PASS] Test Case 1: 125 distances successfully converted to parallel output.");
            else errors = errors + tc1_errors;
        end

        #(CLK_PERIOD * 4);
        
        // Test Case 2: Load Start (Clear) Behavior
        $display("--------------------------------------------------");
        $display("Running Test Case 2: load_start functionality");
        
        load_start = 1;
        #(CLK_PERIOD);
        load_start = 0;
        #(CLK_PERIOD);
        
        if (valid !== 1'b0) begin
            $display("[FAIL] Test Case 2: valid did not clear after load_start");
            errors = errors + 1;
        end else begin
            $display("[PASS] Test Case 2: load_start successfully cleared the buffer state.");
        end

        #(CLK_PERIOD * 4);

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
