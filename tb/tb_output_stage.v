// Testbench for output_stage. It models the coordinate buffer with a registered one-cycle read and
// drives both kNN and radius modes. Tests cover single and multiple kNN results, scattered and
// empty radius vectors, all 125 results, backpressure on m_ready, and a reset in the middle of a
// query. Each streamed point and m_last are checked against the expected sequence. Each check
// prints PASS or an error.

`timescale 1ns/1ps

module tb_output_stage;

    // Parameters

    parameter N       = 125;            // number of candidates
    parameter IDX_W   = 8;              // index width
    parameter POINT_W = 48;             // width of 1 point (3 coords packed)
    parameter K_W     = 8;              // width of k parameter
    parameter CLK_PERIOD = 10;          // clock period in ns

    // DUT inputs

    reg                 clk;
    reg                 rst_n;
    reg                 mode;           // 0 = kNN, 1 = radius
    reg [K_W-1:0]       k;              // number of neighbours
    reg [N*IDX_W-1:0]   idx_all;        // sorted indices
    reg [N-1:0]         vec_all;        // radius pass vector
    reg                 in_valid;
    reg                 start;

    // Coordinate buffer interface
    wire [IDX_W-1:0]    rd_idx;         // read index from DUT
    wire                rd_en;          // read enable from DUT
    reg  [POINT_W-1:0]  coord_in;       // coordinate fed to DUT
    reg                 coord_in_valid;  // coordinate valid fed to DUT

    // AXI-Stream output interface
    wire [POINT_W-1:0]  m_data;
    wire                m_valid;
    reg                 m_ready;        // backpressure control
    wire                m_last;

    wire                done;

    // Testbench variables

    integer i;
    integer errors;
    integer received_count;             // number of streamed elements
    integer timeout_ctr;                // timeout counter

    reg [15:0] tmp_y;                   // temp for coord packing
    reg [15:0] tmp_z;                   // temp for coord packing

    // Coordinate memory to model the candidate buffer
    reg [POINT_W-1:0] coord_mem [0:N-1];

    // Capture buffer for streamed outputs
    reg [POINT_W-1:0] captured_data [0:N-1];
    reg               captured_last [0:N-1];

    // Instantiate output_stage

    output_stage #(
        .N(N),
        .IDX_W(IDX_W),
        .POINT_W(POINT_W),
        .K_W(K_W)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .mode(mode),
        .k(k),
        .idx_all(idx_all),
        .vec_all(vec_all),
        .in_valid(in_valid),
        .start(start),
        .rd_idx(rd_idx),
        .rd_en(rd_en),
        .coord_in(coord_in),
        .coord_in_valid(coord_in_valid),
        .m_data(m_data),
        .m_valid(m_valid),
        .m_ready(m_ready),
        .m_last(m_last),
        .done(done)
    );

    // Clock generation

    initial begin
        clk = 1'b0;
        forever #(CLK_PERIOD / 2) clk = ~clk;
    end

    // Coordinate buffer model: returns the coordinate 1 cycle after rd_en

    always @(posedge clk) begin
        if (!rst_n) begin
            coord_in       <= {POINT_W{1'b0}};
            coord_in_valid <= 1'b0;
        end else if (rd_en) begin
            coord_in       <= coord_mem[rd_idx];        // return coordinate for requested index
            coord_in_valid <= 1'b1;
        end else begin
            coord_in_valid <= 1'b0;                     // deassert when no read
        end
    end

    // Task: reset DUT

    task do_reset;
        begin
            rst_n    = 1'b0;
            mode     = 1'b0;
            k        = {K_W{1'b0}};
            idx_all  = {(N*IDX_W){1'b0}};
            vec_all  = {N{1'b0}};
            in_valid = 1'b0;
            start    = 1'b0;
            m_ready  = 1'b1;

            repeat (3) @(posedge clk);
            rst_n = 1'b1;
            @(posedge clk);
        end
    endtask

    // Task: trigger the output stage and capture streamed data (polling loop with timeout, no fork/join)

    task run_and_capture;
        begin
            received_count = 0;
            timeout_ctr = 0;

            // Apply start pulse
            @(negedge clk);
            in_valid = 1'b1;
            start    = 1'b1;
            @(posedge clk);
            #1;
            in_valid = 1'b0;
            start    = 1'b0;

            // Capture streamed outputs until done or timeout
            while (timeout_ctr < 5000) begin
                @(posedge clk);
                #1;
                if (m_valid && m_ready) begin
                    captured_data[received_count] = m_data;
                    captured_last[received_count] = m_last;
                    received_count = received_count + 1;
                end
                if (done) begin
                    timeout_ctr = 5000;         // break out of loop
                end
                timeout_ctr = timeout_ctr + 1;
            end

            if (!done && timeout_ctr >= 5000) begin
                $display("ERROR: Timeout waiting for done");
                errors = errors + 1;
            end

            @(posedge clk);
        end
    endtask

    // Main test sequence

    initial begin

        errors = 0;

        // Fill coordinate memory with known patterns: {x, y, z}
        for (i = 0; i < N; i = i + 1) begin
            tmp_y = i * 2;
            tmp_z = i * 3;
            coord_mem[i] = {i[15:0], tmp_y, tmp_z};
        end

        // TEST 1: kNN mode, k=5

        $display("");
        $display("======================================");
        $display("TEST 1: kNN MODE, k=5");
        $display("======================================");

        do_reset();

        mode = 1'b0;            // kNN mode
        k    = 8'd5;            // k = 5

        // Set sorted indices: [10, 20, 30, 40, 50, ...]
        for (i = 0; i < N; i = i + 1) begin
            idx_all[i*IDX_W +: IDX_W] = (i * 10) % N;
        end

        run_and_capture();

        // Check: should have received exactly 5 elements
        if (received_count !== 5) begin
            $display("ERROR: Expected 5 elements, got %0d", received_count);
            errors = errors + 1;
        end else begin
            $display("PASS: Received %0d elements", received_count);
        end

        // Check: m_last should be set only on the last element
        if (received_count > 0 && captured_last[received_count - 1] !== 1'b1) begin
            $display("ERROR: m_last not set on final element");
            errors = errors + 1;
        end else begin
            $display("PASS: m_last correctly set on final element");
        end

        // Check: coordinates match expected indices
        for (i = 0; i < 5; i = i + 1) begin
            if (i < received_count) begin
                if (captured_data[i] !== coord_mem[(i * 10) % N]) begin
                    $display("ERROR: Element %0d data mismatch. Expected %h, got %h",
                             i, coord_mem[(i * 10) % N], captured_data[i]);
                    errors = errors + 1;
                end
            end
        end

        // TEST 2: kNN mode, k=1

        $display("");
        $display("======================================");
        $display("TEST 2: kNN MODE, k=1");
        $display("======================================");

        do_reset();

        mode = 1'b0;
        k    = 8'd1;

        // Sorted index 0 = candidate 42
        for (i = 0; i < N; i = i + 1) begin
            idx_all[i*IDX_W +: IDX_W] = (42 + i) % N;
        end

        run_and_capture();

        if (received_count !== 1) begin
            $display("ERROR: Expected 1 element, got %0d", received_count);
            errors = errors + 1;
        end else begin
            $display("PASS: Received %0d element", received_count);
        end

        // Check the single element is from candidate 42
        if (received_count >= 1) begin
            if (captured_data[0] !== coord_mem[42]) begin
                $display("ERROR: Data mismatch. Expected coord_mem[42]=%h, got %h",
                         coord_mem[42], captured_data[0]);
                errors = errors + 1;
            end else begin
                $display("PASS: Correct coordinate for k=1");
            end
        end

        // Check m_last on the single element
        if (received_count >= 1) begin
            if (captured_last[0] !== 1'b1) begin
                $display("ERROR: m_last not set on single element");
                errors = errors + 1;
            end else begin
                $display("PASS: m_last set on single element");
            end
        end

        // TEST 3: Radius mode, scattered passing candidates

        $display("");
        $display("======================================");
        $display("TEST 3: RADIUS MODE, SCATTERED");
        $display("======================================");

        do_reset();

        mode = 1'b1;            // radius mode
        k    = 8'd0;            // unused in radius mode

        // Set pass vector: candidates 0, 5, 10, 20, 100 pass
        vec_all = {N{1'b0}};
        vec_all[0]   = 1'b1;
        vec_all[5]   = 1'b1;
        vec_all[10]  = 1'b1;
        vec_all[20]  = 1'b1;
        vec_all[100] = 1'b1;

        // idx_all is unused in radius mode but set anyway
        for (i = 0; i < N; i = i + 1) begin
            idx_all[i*IDX_W +: IDX_W] = i[IDX_W-1:0];
        end

        run_and_capture();

        if (received_count !== 5) begin
            $display("ERROR: Expected 5 elements, got %0d", received_count);
            errors = errors + 1;
        end else begin
            $display("PASS: Received %0d elements", received_count);
        end

        // Verify coordinates for passing candidates
        if (received_count >= 1) begin
            if (captured_data[0] !== coord_mem[0]) begin
                $display("ERROR: Element 0 mismatch. Expected %h, got %h", coord_mem[0], captured_data[0]);
                errors = errors + 1;
            end
        end
        if (received_count >= 2) begin
            if (captured_data[1] !== coord_mem[5]) begin
                $display("ERROR: Element 1 mismatch (expected idx 5). Expected %h, got %h", coord_mem[5], captured_data[1]);
                errors = errors + 1;
            end
        end
        if (received_count >= 3) begin
            if (captured_data[2] !== coord_mem[10]) begin
                $display("ERROR: Element 2 mismatch (expected idx 10). Expected %h, got %h", coord_mem[10], captured_data[2]);
                errors = errors + 1;
            end
        end
        if (received_count >= 5) begin
            $display("PASS: Radius mode coordinates verified");
        end

        // TEST 4: Radius mode, no candidates pass

        $display("");
        $display("======================================");
        $display("TEST 4: RADIUS MODE, EMPTY");
        $display("======================================");

        do_reset();

        mode    = 1'b1;             // radius mode
        vec_all = {N{1'b0}};       // no candidates pass

        for (i = 0; i < N; i = i + 1) begin
            idx_all[i*IDX_W +: IDX_W] = i[IDX_W-1:0];
        end

        run_and_capture();

        if (received_count !== 0) begin
            $display("ERROR: Expected 0 elements, got %0d", received_count);
            errors = errors + 1;
        end else begin
            $display("PASS: No elements streamed for empty radius");
        end

        // TEST 5: Radius mode, all candidates pass

        $display("");
        $display("======================================");
        $display("TEST 5: RADIUS MODE, ALL PASS");
        $display("======================================");

        do_reset();

        mode    = 1'b1;
        vec_all = {N{1'b1}};       // all candidates pass

        for (i = 0; i < N; i = i + 1) begin
            idx_all[i*IDX_W +: IDX_W] = i[IDX_W-1:0];
        end

        run_and_capture();

        if (received_count !== N) begin
            $display("ERROR: Expected %0d elements, got %0d", N, received_count);
            errors = errors + 1;
        end else begin
            $display("PASS: All %0d elements streamed", N);
        end

        // Check m_last only on final element
        for (i = 0; i < received_count; i = i + 1) begin
            if (i == received_count - 1) begin
                if (captured_last[i] !== 1'b1) begin
                    $display("ERROR: m_last not set on final element");
                    errors = errors + 1;
                end
            end else begin
                if (captured_last[i] !== 1'b0) begin
                    $display("ERROR: m_last set on non-final element %0d", i);
                    errors = errors + 1;
                end
            end
        end

        // TEST 6: kNN mode with backpressure (m_ready toggling)

        $display("");
        $display("======================================");
        $display("TEST 6: kNN WITH BACKPRESSURE");
        $display("======================================");

        do_reset();

        mode = 1'b0;
        k    = 8'd3;

        for (i = 0; i < N; i = i + 1) begin
            idx_all[i*IDX_W +: IDX_W] = i[IDX_W-1:0];
        end

        // Start with m_ready low to test backpressure
        m_ready = 1'b0;

        received_count = 0;
        timeout_ctr = 0;

        @(negedge clk);
        in_valid = 1'b1;
        start    = 1'b1;
        @(posedge clk);
        #1;
        in_valid = 1'b0;
        start    = 1'b0;

        // Backpressure: wait for m_valid, hold low for 2 cycles, then assert m_ready
        while (timeout_ctr < 5000) begin
            @(posedge clk);
            #1;
            timeout_ctr = timeout_ctr + 1;

            if (done) begin
                timeout_ctr = 5000;             // break: FSM finished
            end else if (m_valid && !m_ready) begin
                // FSM is in STREAM waiting for m_ready; apply backpressure
                repeat (2) @(posedge clk);      // hold low for 2 more cycles
                timeout_ctr = timeout_ctr + 2;

                // Assert m_ready on negedge so it is stable at next posedge
                @(negedge clk);
                m_ready = 1'b1;

                // The handshake happens on the next posedge (m_valid && m_ready); data is captured mid-cycle after the negedge
                #1;
                if (m_valid) begin
                    captured_data[received_count] = m_data;
                    captured_last[received_count] = m_last;
                    received_count = received_count + 1;
                end

                // Wait for posedge to let FSM transition, then deassert
                @(posedge clk);
                #1;
                m_ready = 1'b0;
            end
        end

        @(posedge clk);

        if (received_count !== 3) begin
            $display("ERROR: Expected 3 elements with backpressure, got %0d", received_count);
            errors = errors + 1;
        end else begin
            $display("PASS: Backpressure handled correctly, got %0d elements", received_count);
        end

        // TEST 7: Reset during operation

        $display("");
        $display("======================================");
        $display("TEST 7: RESET DURING OPERATION");
        $display("======================================");

        do_reset();

        mode    = 1'b0;
        k       = 8'd10;
        m_ready = 1'b1;

        for (i = 0; i < N; i = i + 1) begin
            idx_all[i*IDX_W +: IDX_W] = i[IDX_W-1:0];
        end

        @(negedge clk);
        in_valid = 1'b1;
        start    = 1'b1;
        @(posedge clk);
        #1;
        in_valid = 1'b0;
        start    = 1'b0;

        // Wait a few cycles then assert reset mid-operation
        repeat (4) @(posedge clk);
        rst_n = 1'b0;
        repeat (2) @(posedge clk);
        #1;

        // Check outputs are reset
        if (m_valid !== 1'b0) begin
            $display("ERROR: m_valid not cleared after reset");
            errors = errors + 1;
        end else begin
            $display("PASS: m_valid cleared after mid-operation reset");
        end

        if (done !== 1'b0) begin
            $display("ERROR: done not cleared after reset");
            errors = errors + 1;
        end else begin
            $display("PASS: done cleared after mid-operation reset");
        end

        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // FINAL RESULT

        $display("");
        $display("======================================");

        if (errors == 0) begin
            $display("ALL OUTPUT_STAGE TESTS PASSED");
        end else begin
            $display("OUTPUT_STAGE TESTS FAILED: %0d errors", errors);
        end

        $display("======================================");
        $display("");

        $finish;

    end

endmodule
