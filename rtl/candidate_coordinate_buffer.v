// candidate_coord_buffer: stores the (x, y, z) of the 125 candidates of the current query. It is
// written in lockstep with the distance engine, so position i holds candidate i. The output stage
// looks up one index per cycle to turn a result index back into a point. The read is registered:
// coord_out and coord_valid appear one cycle after rd_en. full rises after the 125th write and
// load_start clears the buffer.

module candidate_coord_buffer #(
    parameter N = 125,          //number of candidates        //parameters as per spec sheet
    parameter COORD_W = 16,     // width of one coord
    parameter POINT_W = 48,     // width of 1 point (3 coords)
    parameter IDX_W = 9         // index width
) (
    input wire clk,             
    input wire rst_n,           // active low, synchronous reset
    input wire load_start,
    input wire wr_en,
    input wire signed [COORD_W-1:0] wr_x,
    input wire signed [COORD_W-1:0] wr_y,
    input wire signed [COORD_W-1:0] wr_z,
    input wire [IDX_W-1:0] rd_idx,              // to read an index
    input wire rd_en,                       
    output reg [POINT_W-1:0] coord_out,
    output reg coord_valid,               
    output wire full
);

    reg [POINT_W-1:0] coord_mem [0:N-1];            // candidate coordinate buffer (125*48 bits approx 6k bits)
    reg [IDX_W-1:0] wr_ptr;     // write pointer to maintain count of candidates
    reg full_reg;               // 1 once 124 candidates' coords have been written 

    always @(posedge clk) begin         
        if (!rst_n) 
        begin           // active low -> reset 
            wr_ptr <= {IDX_W{1'b0}};
            full_reg <= 1'b0;
            coord_out <= {POINT_W{1'b0}};
            coord_valid <= 1'b0;
        end
        else if (load_start)        // clearing buffer for a possible new batch 
        begin
            wr_ptr <= {IDX_W{1'b0}};
            full_reg <= 1'b0;
            coord_out <= {POINT_W{1'b0}};
            coord_valid <= 1'b0;
        end
        else 
        begin
            if (wr_en && !full_reg) 
            begin
                coord_mem[wr_ptr] <= {wr_x, wr_y, wr_z};

                if (wr_ptr == N-1) 
                begin
                    full_reg <= 1'b1;           // checks if pointer is at 125 and sends the full signal
                end
                else begin
                    wr_ptr <= wr_ptr + 1'b1;        // else increment the pointer
                end
            end
            
            if (rd_en && (rd_idx < N)) begin
                coord_out <= coord_mem[rd_idx];
                coord_valid <= 1'b1;
            end else begin
                coord_out <= {POINT_W{1'b0}};
                coord_valid <= 1'b0;
            end
        end
    end                     // if no condition matches, then all the registers maintain their previous values (default condition)

    assign full = full_reg;

endmodule
