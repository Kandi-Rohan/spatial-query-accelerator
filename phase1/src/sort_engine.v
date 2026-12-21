// sort_engine: orders the 125 distances (padded to 128 with DIST_MAX) and outputs their indices,
// nearest first. It is a folded bitonic sorter built on Stone's perfect shuffle: one column of 64
// compare-and-swap cells is reused every clock. Cell q always compares R[q] with R[q+64] and
// writes R[2q] and R[2q+1], so the wiring is fixed. The first LOGN-1 = 6 steps of stage 1 only
// shuffle, so the load writes the entries straight into the positions they would reach after those
// 6 shuffles (pure wiring, no extra logic). A sort then takes 43 steps and out_valid arrives 45
// cycles after start, with one compare level of logic per clock. A start pulse during a sort is
// ignored.

module sort_engine #(
    parameter N        = 125,
    parameter NPAD     = 128,              // power of two, >= N
    parameter DIST_W   = 36,
    parameter IDX_W    = 8,
    parameter DIST_MAX = 36'hF_FFFF_FFFF
) (
    input  wire                   clk,
    input  wire                   rst_n,
    input  wire [N*DIST_W-1:0]    dist_all,
    input  wire                   in_valid,
    input  wire                   start,
    output reg  [N*IDX_W-1:0]     idx_out,
    output reg                    out_valid,
    output reg                    done
);

    localparam ENTRY_W = DIST_W + IDX_W;
    localparam LOGN    = $clog2(NPAD);     // 7
    localparam HALF    = NPAD / 2;         // 64 CAS cells

    // state
    reg [ENTRY_W-1:0] r [0:NPAD-1];
    reg               busy;
    reg [3:0]         stage;               // m = 1 .. LOGN
    reg [3:0]         sub;                 // u = 0 .. LOGN-1

    // Step control shared by all cells: compare only in the last m steps of stage m, otherwise just shuffle
    wire       cmp_en  = (sub >= LOGN - stage);
    // Direction is bit m of the logical index, which sits at physical bit (m + sub + 1) mod LOGN after this shuffle
    wire [4:0] dsum    = stage + sub + 5'd1;
    wire [3:0] dpos    = dsum % LOGN;
    wire       all_asc = (stage == LOGN);  // final merge: everything ascending
    wire       last    = (stage == LOGN) && (sub == LOGN - 1);

    // one CAS column, fixed wiring
    wire [ENTRY_W-1:0] nxt [0:NPAD-1];

    genvar q;
    generate
        for (q = 0; q < HALF; q = q + 1) begin : GEN_CAS
            wire [ENTRY_W-1:0] a = r[q];
            wire [ENTRY_W-1:0] b = r[q + HALF];
            // Descending if logical index bit m is 1; dpos == 0 means bit 0 of 2q, which is always 0, so ascending
            wire q_bit = (dpos == 0) ? 1'b0 : ((q >> (dpos - 1)) & 1);
            wire desc  = !all_asc && q_bit;
            wire swap  = cmp_en && (desc ? (a < b) : (a > b));
            assign nxt[2*q]     = swap ? b : a;
            assign nxt[2*q + 1] = swap ? a : b;
        end
    endgenerate

    // control / registers
    integer i;
    always @(posedge clk) begin
        if (!rst_n) begin
            busy      <= 1'b0;
            stage     <= 4'd1;
            sub       <= 4'd0;
            idx_out   <= {N*IDX_W{1'b0}};
            out_valid <= 1'b0;
            done      <= 1'b0;
            for (i = 0; i < NPAD; i = i + 1) r[i] <= {ENTRY_W{1'b0}};
        end else begin
            out_valid <= 1'b0;

            if (!busy) begin
                if (in_valid && start) begin
                    // Load real entries, then DIST_MAX padding up to NPAD. Entry i goes to position
                    // rotate-right-by-1(i), where LOGN-1 shuffles would put it, so stage 1 starts at
                    // its only compare step
                    for (i = 0; i < N; i = i + 1)
                        r[(i >> 1) | ((i % 2) << (LOGN - 1))] <= {dist_all[i*DIST_W +: DIST_W], i[IDX_W-1:0]};
                    for (i = N; i < NPAD; i = i + 1)
                        r[(i >> 1) | ((i % 2) << (LOGN - 1))] <= {DIST_MAX[DIST_W-1:0], i[IDX_W-1:0]};
                    busy  <= 1'b1;
                    stage <= 4'd1;
                    sub   <= LOGN - 1;
                    done  <= 1'b0;
                end
            end else begin
                for (i = 0; i < NPAD; i = i + 1) r[i] <= nxt[i];

                if (last) begin
                    // Final step: take the sorted order straight from the column
                    for (i = 0; i < N; i = i + 1)
                        idx_out[i*IDX_W +: IDX_W] <= nxt[i][IDX_W-1:0];
                    out_valid <= 1'b1;
                    done      <= 1'b1;
                    busy      <= 1'b0;
                end else if (sub == LOGN - 1) begin
                    sub   <= 4'd0;
                    stage <= stage + 4'd1;
                end else begin
                    sub <= sub + 4'd1;
                end
            end
        end
    end

endmodule
