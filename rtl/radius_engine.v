// radius_engine: decides for all 125 candidates at once whether each lies within the search
// radius. It compares every squared distance from Buffer A with r_squared using 125 parallel
// comparators. A distance equal to r_squared passes, and empty candidates (DIST_MAX) never pass.
// The result is a 125-bit vector where bit i belongs to candidate i. out_valid pulses when the
// vector is ready.

module radius_engine #(
    parameter N = 125,          // parameters
    parameter DIST_W = 36       // width of each distance value
) ( 
    input  wire clk,
    input  wire rst_n,      // active low, synchronous 

    input  wire [N*DIST_W-1:0] dist_all,            // entire set of distances from distance engine as radius engine processes all candidates in parallel
    input  wire in_valid,
    input  wire [DIST_W-1:0] r_squared,
    input  wire start,

    output wire [N-1:0] pass_vec,       // output containing pass / fail for 125 candidates
    output wire out_valid,          // pass_vec is ready 
    output wire done            // 1 after processing till reset
);

    localparam [DIST_W-1:0] DIST_MAX = {DIST_W{1'b1}};      // dist_max = 8'hFFFFFFFF

    reg [N-1:0] pass_vec_reg;       // actual storage buffer as pass_vec is declared as output wire

    reg out_valid_reg;      // internal register for out_valid as variable inside a sequential block needs to be a reg and out_valid is a wire

    reg done_reg;       // remains high until the next reset; proxy for done inside sequential block

    integer i;      // loop variable

    always @(posedge clk)           // rising edge of clock
    begin

        if (!rst_n)         // reset 
        begin
            pass_vec_reg  <= {N{1'b0}};
            out_valid_reg <= 1'b0;
            done_reg      <= 1'b0;

        end

        else 
        begin
            out_valid_reg <= 1'b0;          // pulse
            if (start && in_valid) 
            begin

                for (i = 0; i < N; i = i + 1) 
                begin

                    // Pass if dist <= r_squared; empty candidates (DIST_MAX) never pass, as a real distance is at most 3*65535^2
                    if ((dist_all[i*DIST_W +: DIST_W] <= r_squared) &&
                        (dist_all[i*DIST_W +: DIST_W] != DIST_MAX))      //comparator
                        pass_vec_reg[i] <= 1'b1;
                    else
                        pass_vec_reg[i] <= 1'b0;

                end

                out_valid_reg <= 1'b1;          // 1 once all entries are read
                done_reg      <= 1'b1;
            end

        end
    end

    assign pass_vec = pass_vec_reg;         // wire assignments to their register counterparts
    assign out_valid = out_valid_reg;
    assign done = done_reg;

endmodule
