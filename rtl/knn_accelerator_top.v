// knn_accelerator_top: the Phase 1 top level that answers a kNN or radius query over 125
// candidates. It connects the distance engine, Buffer A, sort engine, radius engine, both Buffer B
// variants, the candidate coordinate buffer and the output stage. A small FSM feeds the
// candidates, starts sort and radius together, waits for both results and then runs the output
// stage. It counts the real (non-empty) candidates and caps k at that count, so empty candidates
// are never streamed. Results leave as an AXI-Stream of 48-bit points with m_last on the final
// point.

`timescale 1ns/1ps

module knn_accelerator_top #(
    parameter N       = 125,
    parameter COORD_W = 16,
    parameter POINT_W = 3 * COORD_W,       // 48
    parameter DIST_W  = 36,
    parameter IDX_W   = 8,
    parameter K_W     = 8
) (
    input  wire                         clk,
    input  wire                         rst_n,          // active-low synchronous reset

    // Control
    input  wire                         start,          // pulse to begin a new query
    input  wire                         mode,           // 0 = kNN, 1 = radius
    input  wire [K_W-1:0]              k,              // number of neighbours (kNN mode)
    input  wire [DIST_W-1:0]           r_squared,      // squared radius threshold (radius mode)

    // Reference point
    input  wire signed [COORD_W-1:0]   ref_x,
    input  wire signed [COORD_W-1:0]   ref_y,
    input  wire signed [COORD_W-1:0]   ref_z,

    // Candidate stream
    input  wire                         in_valid,       // candidate on in_x/y/z is valid
    input  wire signed [COORD_W-1:0]   in_x,
    input  wire signed [COORD_W-1:0]   in_y,
    input  wire signed [COORD_W-1:0]   in_z,
    input  wire                         in_empty,       // candidate slot is empty -> dist=MAX

    // AXI-Stream output (final coordinates)
    output wire [POINT_W-1:0]          m_data,
    output wire                         m_valid,
    input  wire                         m_ready,
    output wire                         m_last,

    // Status
    output wire                         done            // 1-cycle pulse when query is complete
);

    // FSM state encoding
    localparam S_IDLE     = 3'd0;       // waiting for start
    localparam S_FEED     = 3'd1;       // candidates being fed
    localparam S_WAIT_SR  = 3'd3;       // wait for sort + radius results
    localparam S_WAIT_OUT = 3'd5;       // wait for output stage to finish
    // The old one-cycle trigger states (S_SORT_RAD, S_OUTPUT, S_DONE) are gone: each trigger now
    // fires on the cycle its condition is first seen, which saves 3 cycles per query.

    reg [2:0] state;

    // Latched configuration (captured on start)
    reg                 mode_reg;
    reg [K_W-1:0]       k_reg;
    reg [DIST_W-1:0]    r_squared_reg;

    // Internal inter-module wires

    // Distance engine
    wire [DIST_W-1:0]   de_out_dist;
    wire                de_out_valid;
    wire                de_done;

    // Buffer A (distance buffer, 125 x 36)
    wire                buf_a_valid;
    wire [N*DIST_W-1:0] buf_a_dist_all;

    // Sort engine
    wire [N*IDX_W-1:0]  sort_idx_out;
    wire                sort_out_valid;
    wire                sort_done_w;

    // Buffer B (sorted index buffer, 125 x 8)
    wire                buf_b_valid;
    wire [N*IDX_W-1:0]  buf_b_idx_all;

    // Radius engine
    wire [N-1:0]        radius_pass_vec;
    wire                radius_out_valid;
    wire                radius_done_w;

    // Buffer B radius (pass-vector buffer, 125 x 1)
    wire                buf_b_rad_valid;
    wire [N-1:0]        buf_b_rad_vec_all;

    // Candidate coordinate buffer (125 x 48)
    wire [POINT_W-1:0]  ccb_coord_out;
    wire                ccb_coord_valid;
    wire                ccb_full;

    // Output stage
    wire [IDX_W-1:0]    os_rd_idx;
    wire                os_rd_en;
    wire                os_done;

    // Control signal generation

    // Pulse on the clock edge where start is sampled in IDLE
    wire init_pulse     = (state == S_IDLE) && start;

    // Count real (non-empty) candidates; empties sort last, so capping k at n_real keeps them out of the kNN output
    reg [7:0] n_real;
    always @(posedge clk) begin
        if (!rst_n || init_pulse)
            n_real <= 8'd0;
        else if (in_valid && (state == S_FEED) && !in_empty && !ccb_full)
            n_real <= n_real + 8'd1;
    end
    wire [K_W-1:0] k_eff = ({{(16-K_W){1'b0}}, k_reg} > {8'd0, n_real}) ? n_real[K_W-1:0] : k_reg;

    // Gate candidate inputs so they only reach sub-modules during FEED
    wire de_in_valid    = in_valid && (state == S_FEED);
    wire ccb_wr_en      = in_valid && (state == S_FEED);

    // Sort / radius engine start pulses: the cycle Buffer A first reports all 125 distances
    wire sort_start     = (state == S_FEED) && buf_a_valid;
    wire radius_start   = sort_start;

    // Output stage trigger: the cycle both results are first seen in their buffers
    wire sr_ready;
    wire os_start       = (state == S_WAIT_SR) && sr_ready;
    wire os_in_valid    = os_start;

    // Sort / radius completion flags: capture the 1-cycle out_valid pulses to know when both are done
    reg sort_result_ready;
    reg radius_result_ready;

    always @(posedge clk) begin
        if (!rst_n) begin
            sort_result_ready   <= 1'b0;
            radius_result_ready <= 1'b0;
        end else if (sort_start) begin
            // Clear flags when triggering sort + radius
            sort_result_ready   <= 1'b0;
            radius_result_ready <= 1'b0;
        end else begin
            if (sort_out_valid)   sort_result_ready   <= 1'b1;
            if (radius_out_valid) radius_result_ready <= 1'b1;
        end
    end

    assign sr_ready = sort_result_ready && radius_result_ready;

    // Top-level FSM
    always @(posedge clk) begin
        if (!rst_n) begin
            state         <= S_IDLE;
            mode_reg      <= 1'b0;
            k_reg         <= {K_W{1'b0}};
            r_squared_reg <= {DIST_W{1'b0}};
        end else begin
            case (state)
                S_IDLE: begin
                    if (start) begin
                        mode_reg      <= mode;
                        k_reg         <= k;
                        r_squared_reg <= r_squared;
                        state         <= S_FEED;
                    end
                end

                S_FEED: begin
                    // Wait until all 125 distances are buffered in Buffer A
                    if (buf_a_valid) begin
                        state <= S_WAIT_SR;      // sort + radius started this cycle
                    end
                end

                S_WAIT_SR: begin
                    // Wait for both results to be captured in their buffers
                    if (sr_ready) begin
                        state <= S_WAIT_OUT;     // output stage started this cycle
                    end
                end

                S_WAIT_OUT: begin
                    if (os_done) begin
                        state <= S_IDLE;         // done pulses this cycle
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

    // The coordinate buffer read is registered (1-cycle latency), matching the output stage, so it connects directly

    // Top-level output assignment
    assign done = (state == S_WAIT_OUT) && os_done;

    // Sub-module instances

    // 1. Distance Engine (sequential, 4-stage pipeline)
    distance_engine #(
        .N      (N),
        .COORD_W(COORD_W),
        .DIST_W (DIST_W)
    ) u_distance_engine (
        .clk      (clk),
        .rst_n    (rst_n),
        .start    (init_pulse),
        .ref_x    (ref_x),
        .ref_y    (ref_y),
        .ref_z    (ref_z),
        .in_valid (de_in_valid),
        .in_x     (in_x),
        .in_y     (in_y),
        .in_z     (in_z),
        .in_empty (in_empty),
        .out_dist (de_out_dist),
        .out_valid(de_out_valid),
        .done     (de_done)
    );

    // 2. Buffer A - Distance Buffer (125 x 36)
    buffer_a #(
        .N     (N),
        .DIST_W(DIST_W)
    ) u_buffer_a (
        .clk       (clk),
        .rst_n     (rst_n),
        .load_start(init_pulse),
        .wr_en     (de_out_valid),
        .wr_dist   (de_out_dist),
        .valid     (buf_a_valid),
        .dist_all  (buf_a_dist_all)
    );

    // 3. Sort Engine (folded bitonic sorter, 64 reused compare-swap cells)
    sort_engine #(
        .N     (N),
        .DIST_W(DIST_W),
        .IDX_W (IDX_W)
    ) u_sort_engine (
        .clk      (clk),
        .rst_n    (rst_n),
        .dist_all (buf_a_dist_all),
        .in_valid (buf_a_valid),
        .start    (sort_start),
        .idx_out  (sort_idx_out),
        .out_valid(sort_out_valid),
        .done     (sort_done_w)
    );

    // 4. Buffer B - Sorted Index Buffer (125 x 8)
    buffer_b #(
        .N    (N),
        .IDX_W(IDX_W)
    ) u_buffer_b (
        .clk    (clk),
        .rst_n  (rst_n),
        .load_en(sort_out_valid),
        .idx_in (sort_idx_out),
        .valid  (buf_b_valid),
        .idx_all(buf_b_idx_all)
    );

    // 5. Radius Engine (parallel threshold comparison)
    radius_engine #(
        .N     (N),
        .DIST_W(DIST_W)
    ) u_radius_engine (
        .clk      (clk),
        .rst_n    (rst_n),
        .dist_all (buf_a_dist_all),
        .in_valid (buf_a_valid),
        .r_squared(r_squared_reg),
        .start    (radius_start),
        .pass_vec (radius_pass_vec),
        .out_valid(radius_out_valid),
        .done     (radius_done_w)
    );

    // 6. Buffer B Radius - Pass-Vector Buffer (125 x 1)
    buffer_b_radius #(
        .N      (N),
        .ENTRY_W(1)
    ) u_buffer_b_radius (
        .clk    (clk),
        .rst_n  (rst_n),
        .load_en(radius_out_valid),
        .vec_in (radius_pass_vec),
        .valid  (buf_b_rad_valid),
        .vec_all(buf_b_rad_vec_all)
    );

    // 7. Candidate Coordinate Buffer (125 x 48)
    candidate_coord_buffer #(
        .N      (N),
        .COORD_W(COORD_W),
        .POINT_W(POINT_W),
        .IDX_W  (IDX_W)
    ) u_candidate_coord_buffer (
        .clk       (clk),
        .rst_n     (rst_n),
        .load_start(init_pulse),
        .wr_en     (ccb_wr_en),
        .wr_x      (in_x),
        .wr_y      (in_y),
        .wr_z      (in_z),
        .rd_idx    (os_rd_idx),
        .rd_en     (os_rd_en),
        .coord_out (ccb_coord_out),
        .coord_valid(ccb_coord_valid),
        .full      (ccb_full)
    );

    // 8. Output Stage (kNN / Radius FSM -> AXI-Stream)
    output_stage #(
        .N      (N),
        .IDX_W  (IDX_W),
        .POINT_W(POINT_W),
        .K_W    (K_W)
    ) u_output_stage (
        .clk           (clk),
        .rst_n         (rst_n),
        .mode          (mode_reg),
        .k             (k_eff),
        .idx_all       (buf_b_idx_all),
        .vec_all       (buf_b_rad_vec_all),
        .in_valid      (os_in_valid),
        .start         (os_start),
        .rd_idx        (os_rd_idx),
        .rd_en         (os_rd_en),
        .coord_in      (ccb_coord_out),
        .coord_in_valid(ccb_coord_valid),
        .m_data        (m_data),
        .m_valid       (m_valid),
        .m_ready       (m_ready),
        .m_last        (m_last),
        .done          (os_done)
    );

endmodule
