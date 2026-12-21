// buffer_b (sorted index buffer): holds the 125 candidate indices in order of increasing distance.
// The whole sorted set is latched in one cycle on load_en, driven by the sort engine's out_valid.
// All entries are exposed in parallel on idx_all, entry 0 being the nearest candidate. Only
// indices are stored; the distances were just the sort key. valid rises once a set has been
// latched.

module buffer_b #(
    parameter N = 125,
    parameter IDX_W = 8         // width of index (0->124 covered in 8 bits)
) (
    input  wire clk,
    input  wire rst_n,              // active-low, synchronous

    input  wire load_en,            // when 1, all 125 indices will be stored
    input  wire [N*IDX_W-1:0] idx_in,       // carries all 125 sorted indices

    output wire valid,               // 1 when b contains a sorted set
    output wire [N*IDX_W-1:0] idx_all       // displays all 125 indices in parallel
);

    reg [IDX_W-1:0] idx_mem [0:N-1];            // actual storage inside b; (8 bits, 125 candidates)

    reg valid_reg;      //internal valid register

    integer i;      // loop counter

    always @(posedge clk)           // sequential logic
    begin
        if (!rst_n)     // reset 
        begin
            valid_reg <= 1'b0;

            for (i = 0; i < N; i = i + 1)
            begin
                idx_mem[i] <= {IDX_W{1'b0}};        // clear the buffer
            end
        end

        else if (load_en)           // to capture the indices from sort engine
        begin
            for (i = 0; i < N; i = i + 1)
            begin
                idx_mem[i] <= idx_in[i*IDX_W +: IDX_W];
            end
            valid_reg <= 1'b1;   // once done
        end
    end

    genvar j;               // to wire all the indices simultaneously to idx_all

    generate
        for (j = 0; j < N; j = j + 1)
        begin : GEN_IDX_ALL         // generated block name

            assign idx_all[j*IDX_W +: IDX_W] = idx_mem[j];      // idx_all[start:width]

        end
    endgenerate

    assign valid = valid_reg;

endmodule
