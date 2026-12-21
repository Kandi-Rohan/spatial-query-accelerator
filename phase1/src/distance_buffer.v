// buffer_a (distance buffer): collects the 125 squared distances produced by the distance engine.
// Distances arrive one per cycle and are written at an incrementing pointer, so the position is
// the candidate index. All 125 entries are exposed at once on dist_all for the sort and radius
// engines. valid rises after the 125th write and load_start resets the pointer. It is a 125 x
// 36-bit register array because the sort needs every value in the same cycle.

module buffer_a #(              // parameters 
    parameter N = 125,              //as per spec sheet 
    parameter DIST_W = 36
) (                     // module ports
    input  wire clk,
    input  wire rst_n,          // active low, synchronous 

    input  wire load_start,
    input  wire wr_en,
    input  wire [DIST_W-1:0] wr_dist,

    output wire valid,          // 1 after 125 reads
    output wire [N*DIST_W-1:0] dist_all     // contains all outputs simultaneously
);

    reg [DIST_W-1:0] dist_mem [0:N-1];   // (36 bits, 125 candidates memory)

    reg [7:0] wr_ptr;    // to keep count of the outputs

    reg valid_reg;          // 1 if all 125 candidates are done being written 
                            // valid cant be used since its declared as a wire and wire cant be inside the sequential always block

    always @(posedge clk)           // sequential logic
    begin

        if (!rst_n)             // reset 
        begin           
            wr_ptr    <= 8'd0;
            valid_reg <= 1'b0;
        end

        else if (load_start)            // new batch of outputs 
        begin
            wr_ptr    <= 8'd0;
            valid_reg <= 1'b0;
        end

        else if (wr_en && !valid_reg)           // !valid_reg to check whether buffer is full or not 
        begin

            dist_mem[wr_ptr] <= wr_dist;            // store the dist

            if (wr_ptr == N-1)              // last entry check to make valid register 1 
            begin
                valid_reg <= 1'b1;
            end

            else 
            begin
                wr_ptr <= wr_ptr + 1'b1;
            end
        end
    end

    genvar i;               // instead of 'writing' all distances from memory one by one, we generate them using genvar

    generate            // like a for statement but for hardware assignment
        for (i = 0; i < N; i = i + 1) 
        begin : GEN_DIST_ALL            // name of generated block (helpful for debugging)

            assign dist_all[i*DIST_W +: DIST_W] = dist_mem[i];              // dist_all[start:width]

        end
    endgenerate

    assign valid = valid_reg;   

endmodule
