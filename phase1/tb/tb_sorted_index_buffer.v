// Testbench for buffer_b (the sorted index buffer). It loads a set of 125 indices and checks that
// they are stored and read back correctly in parallel. It then applies reset and checks that valid
// and the contents are cleared. Finally it loads a new set and checks it replaces the old one. The
// run ends with an error count.

`timescale 1ns / 1ps

module tb_sorted_index_buffer;

    // Parameters matching the buffer_b module
    parameter N = 125;
    parameter IDX_W = 8;
    parameter CLK_PERIOD = 10;

    // Inputs
    reg clk;
    reg rst_n;
    reg load_en;
    reg [N*IDX_W-1:0] idx_in;

    // Outputs
    wire valid;
    wire [N*IDX_W-1:0] idx_all;

    // Instantiate the Unit Under Test (UUT)
    buffer_b #(
        .N(N),
        .IDX_W(IDX_W)
    ) uut (
        .clk(clk),
        .rst_n(rst_n),
        .load_en(load_en),
        .idx_in(idx_in),
        .valid(valid),
        .idx_all(idx_all)
    );

    // Clock generation
    initial begin
        clk = 0;
        forever #(CLK_PERIOD/2) clk = ~clk;
    end

    // Test stimulus and checking
    integer i;
    integer errors = 0;
    integer rst_errors = 0;
    integer tc3_errors = 0;
    
    initial begin
        // Initialize Inputs
        rst_n = 0;
        load_en = 0;
        idx_in = 0;
        errors = 0;

        // Wait for global reset
        #(CLK_PERIOD * 2);
        
        // De-assert reset
        rst_n = 1;
        #(CLK_PERIOD * 2);

        // Test Case 1: Load a specific pattern of indices
        $display("--------------------------------------------------");
        $display("Running Test Case 1: Loading ascending indices");
        for (i = 0; i < N; i = i + 1) begin
            idx_in[i*IDX_W +: IDX_W] = i; 
        end
        
        // Assert load_en for one clock cycle
        load_en = 1;
        #(CLK_PERIOD);
        load_en = 0;
        
        // Wait for outputs to settle
        #(CLK_PERIOD);
        
        // Check Test Case 1
        if (valid !== 1'b1) begin
            $display("[FAIL] Test Case 1: valid signal is not 1 after load_en");
            errors = errors + 1;
        end else begin
            for (i = 0; i < N; i = i + 1) begin
                if (idx_all[i*IDX_W +: IDX_W] !== i[IDX_W-1:0]) begin
                    $display("[FAIL] Test Case 1: idx_all mismatch at index %0d. Expected %0d, Got %0d", i, i[IDX_W-1:0], idx_all[i*IDX_W +: IDX_W]);
                    errors = errors + 1;
                end
            end
            if (errors == 0) $display("[PASS] Test Case 1: Data loaded successfully.");
        end

        #(CLK_PERIOD * 4);
        
        // Test Case 2: Reset during operation
        $display("--------------------------------------------------");
        $display("Running Test Case 2: Asynchronous reset test");
        rst_n = 0;
        #(CLK_PERIOD);
        
        // Check Test Case 2
        if (valid !== 1'b0) begin
            $display("[FAIL] Test Case 2: valid signal did not clear on reset");
            errors = errors + 1;
        end else begin
            // Check if buffer is cleared
            rst_errors = 0;
            for (i = 0; i < N; i = i + 1) begin
                if (idx_all[i*IDX_W +: IDX_W] !== 0) begin
                    rst_errors = rst_errors + 1;
                end
            end
            if (rst_errors > 0) begin
                $display("[FAIL] Test Case 2: Buffer not fully cleared on reset");
                errors = errors + 1;
            end else begin
                $display("[PASS] Test Case 2: Reset successfully cleared valid and buffer.");
            end
        end

        #(CLK_PERIOD);
        rst_n = 1;
        #(CLK_PERIOD * 2);

        // Test Case 3: Load another pattern
        $display("--------------------------------------------------");
        $display("Running Test Case 3: Loading descending indices");
        for (i = 0; i < N; i = i + 1) begin
            idx_in[i*IDX_W +: IDX_W] = N - i; 
        end
        
        load_en = 1;
        #(CLK_PERIOD);
        load_en = 0;
        
        // Wait and observe outputs
        #(CLK_PERIOD);

        // Check Test Case 3
        if (valid !== 1'b1) begin
            $display("[FAIL] Test Case 3: valid signal is not 1 after load_en");
            errors = errors + 1;
        end else begin
            tc3_errors = 0;
            for (i = 0; i < N; i = i + 1) begin
                if (idx_all[i*IDX_W +: IDX_W] !== ((N - i) & {IDX_W{1'b1}})) begin
                    $display("[FAIL] Test Case 3: idx_all mismatch at index %0d. Expected %0d, Got %0d", i, (N-i) & {IDX_W{1'b1}}, idx_all[i*IDX_W +: IDX_W]);
                    tc3_errors = tc3_errors + 1;
                end
            end
            if (tc3_errors > 0) begin
                errors = errors + tc3_errors;
            end else begin
                $display("[PASS] Test Case 3: New data loaded successfully.");
            end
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
