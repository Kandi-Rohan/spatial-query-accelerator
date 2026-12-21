// distance_engine: computes the squared Euclidean distance from a reference point to each of 125
// candidate points. It is a three-stage pipeline (subtract, square, add + select) that accepts one
// candidate per clock. Stage widths are 17-bit signed differences, 32-bit squares and a 36-bit
// sum, so results never wrap. A candidate flagged as empty outputs DIST_MAX so it always looks
// farthest. done rises after the 125th result.

module distance_engine #(
    parameter N = 125,
    parameter COORD_W = 16,
    parameter DIST_W = 36
) (
    input  wire clk,
    input  wire rst_n,
    input  wire start,
    input  wire signed [COORD_W-1:0] ref_x,
    input  wire signed [COORD_W-1:0] ref_y,
    input  wire signed [COORD_W-1:0] ref_z,
    input  wire in_valid,
    input  wire signed [COORD_W-1:0] in_x,
    input  wire signed [COORD_W-1:0] in_y,
    input  wire signed [COORD_W-1:0] in_z,
    input  wire in_empty,
    output wire [DIST_W-1:0] out_dist,
    output wire out_valid,
    output wire done
);

localparam [DIST_W-1:0] DIST_MAX = {DIST_W{1'b1}};

// Capture reference point on start pulse
reg signed [COORD_W-1:0] ref_x_reg;
reg signed [COORD_W-1:0] ref_y_reg;
reg signed [COORD_W-1:0] ref_z_reg;

always @(posedge clk) begin
    if (!rst_n) begin
        ref_x_reg <= {COORD_W{1'b0}};
        ref_y_reg <= {COORD_W{1'b0}};
        ref_z_reg <= {COORD_W{1'b0}};
    end else if (start) begin
        ref_x_reg <= ref_x;
        ref_y_reg <= ref_y;
        ref_z_reg <= ref_z;
    end
end

// Track processed candidates
reg [7:0] count;

always @(posedge clk) begin
    if (!rst_n) begin
        count <= 8'd0;
    end else if (start) begin
        count <= 8'd0;
    end else if (in_valid && (count < N)) begin
        count <= count + 1'b1;
    end
end

wire is_last_in = (in_valid && (count == N - 1));

// Stage 1: Difference (Expanded to avoid overflow)
reg signed [COORD_W:0] stg1_dx;
reg signed [COORD_W:0] stg1_dy;
reg signed [COORD_W:0] stg1_dz;
reg stg1_valid;
reg stg1_empty;
reg stg1_last;

always @(posedge clk) begin
    if (!rst_n) begin
        stg1_dx <= 17'd0;
        stg1_dy <= 17'd0;
        stg1_dz <= 17'd0;
        stg1_valid <= 1'b0;
        stg1_empty <= 1'b0;
        stg1_last <= 1'b0;
    end else begin
        stg1_valid <= in_valid;
        stg1_empty <= in_empty;
        stg1_last <= is_last_in;

        if (in_valid) begin
            // Sign extend to 17-bit
            stg1_dx <= $signed({ref_x_reg[COORD_W-1], ref_x_reg}) -
                       $signed({in_x[COORD_W-1], in_x});

            stg1_dy <= $signed({ref_y_reg[COORD_W-1], ref_y_reg}) -
                       $signed({in_y[COORD_W-1], in_y});

            stg1_dz <= $signed({ref_z_reg[COORD_W-1], ref_z_reg}) -
                       $signed({in_z[COORD_W-1], in_z});
        end
    end
end

// Stage 2: Square (17-bit squared fits in 32-bit)
reg [31:0] stg2_dx2;
reg [31:0] stg2_dy2;
reg [31:0] stg2_dz2;
reg stg2_valid;
reg stg2_empty;
reg stg2_last;

always @(posedge clk) begin
    if (!rst_n) begin
        stg2_dx2 <= 32'd0;
        stg2_dy2 <= 32'd0;
        stg2_dz2 <= 32'd0;
        stg2_valid <= 1'b0;
        stg2_empty <= 1'b0;
        stg2_last <= 1'b0;
    end else begin
        stg2_valid <= stg1_valid;
        stg2_empty <= stg1_empty;
        stg2_last <= stg1_last;

        if (stg1_valid) begin
            // Explicit signed multiplication
            stg2_dx2 <= $signed(stg1_dx) * $signed(stg1_dx);
            stg2_dy2 <= $signed(stg1_dy) * $signed(stg1_dy);
            stg2_dz2 <= $signed(stg1_dz) * $signed(stg1_dz);
        end
    end
end

// Stage 3: Sum squares (fits safely in 36-bit) and select DIST_MAX for empty slots in the same
// clock. The select is one 2:1 mux after the adder, so it does not need a stage of its own.
reg [DIST_W-1:0] stg3_dist;
reg stg3_valid;
reg stg3_last;

always @(posedge clk) begin
    if (!rst_n) begin
        stg3_dist <= {DIST_W{1'b0}};
        stg3_valid <= 1'b0;
        stg3_last <= 1'b0;
    end else begin
        stg3_valid <= stg2_valid;
        stg3_last <= stg2_last;

        if (stg2_valid) begin
            stg3_dist <= stg2_empty ? DIST_MAX : (stg2_dx2 + stg2_dy2 + stg2_dz2);
        end
    end
end

// Assert done after pipeline latency
reg done_reg;

always @(posedge clk) begin
    if (!rst_n) begin
        done_reg <= 1'b0;
    end else if (start) begin
        done_reg <= 1'b0;
    end else if (stg3_valid && stg3_last) begin
        done_reg <= 1'b1;
    end
end

assign out_dist = stg3_dist;
assign out_valid = stg3_valid;
assign done = done_reg;

endmodule
