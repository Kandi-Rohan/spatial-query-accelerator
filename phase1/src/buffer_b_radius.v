// buffer_b_radius: holds the 125-bit pass vector produced by the radius engine. The whole vector
// is latched in one cycle on load_en and exposed in parallel on vec_all. Bit i set means candidate
// i lies inside the search radius, so the bit position is the index. It is the Buffer B design
// with 1-bit entries. valid rises once a vector has been latched.

module buffer_b_radius #(
    parameter N = 125,              // parameters
    parameter ENTRY_W = 1           // each entry is either 1/0
) (
    input  wire clk,
    input  wire rst_n,

    input  wire load_en,
    input  wire [N*ENTRY_W-1:0] vec_in,         // input vector 

    output wire valid,
    output wire [N*ENTRY_W-1:0] vec_all             // output vector 
);

    reg [ENTRY_W-1:0] vec_mem [0:N-1];      // 125 x 1 bit memory; actual storage

    reg valid_reg;          // internal register for valid as valid is a wire

    integer i;

    always @(posedge clk) 
    begin        

        if (!rst_n)                 // reset 
        begin

            valid_reg <= 1'b0;

            for (i = 0; i < N; i = i + 1)           // clears memory 
            begin
                vec_mem[i] <= {ENTRY_W{1'b0}};
            end

        end

        else if (load_en) 
        begin

            for (i = 0; i < N; i = i + 1) 
            begin
                vec_mem[i] <= vec_in[i*ENTRY_W +: ENTRY_W];         // mapping to the memory from the input 
            end

            valid_reg <= 1'b1;              // 1 after registering all the inputs (they are done in parallel)

        end

    end

    genvar j;               // creates 125 connections between internal memory and output vector

    generate

        for (j = 0; j < N; j = j + 1) 
        begin : GEN_VEC_ALL

            assign vec_all[j*ENTRY_W +: ENTRY_W] = vec_mem[j];

        end

    endgenerate

    assign valid = valid_reg;        

endmodule
        
