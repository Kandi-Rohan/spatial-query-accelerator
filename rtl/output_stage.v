// output_stage: turns a query result into a stream of 3D points. In kNN mode it takes the first k
// sorted indices; in radius mode it takes every set bit of the pass vector. Each index is looked
// up in the candidate coordinate buffer and sent as one AXI-Stream beat. Beats are held while
// m_ready is low, m_last marks the final point and done follows it. k is capped at N so the
// position counter can never wrap.

`timescale 1ns/1ps

module output_stage #(
    parameter N = 125,
    parameter IDX_W = 8,
    parameter POINT_W = 48,
    parameter K_W = 8
)(
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire                 mode,
    input  wire [K_W-1:0]       k,
    input  wire [N*IDX_W-1:0]   idx_all,
    input  wire [N-1:0]         vec_all,
    input  wire                 in_valid,
    input  wire                 start,
    
    output wire [IDX_W-1:0]     rd_idx,
    output wire                 rd_en,
    input  wire [POINT_W-1:0]   coord_in,
    input  wire                 coord_in_valid,
    
    output wire [POINT_W-1:0]   m_data,
    output wire                 m_valid,
    input  wire                 m_ready,
    output wire                 m_last,
    
    output wire                 done
);

    localparam [K_W-1:0] K_MAX = N;     // largest useful k (pos counter covers 0..N-1)

    localparam IDLE       = 3'd0,
               SCAN       = 3'd1,
               LOOKUP     = 3'd2,
               WAIT_COORD = 3'd3,
               STREAM     = 3'd4,
               DONE_ST    = 3'd5;

    reg [2:0] state, next_state;

    reg                 mode_reg;
    reg [K_W-1:0]       k_reg;
    reg [N*IDX_W-1:0]   idx_all_reg;
    reg [N-1:0]         vec_all_reg;
    
    reg [6:0]           pos;
    reg [6:0]           next_pos;
    
    reg [POINT_W-1:0]   coord_reg;

    reg [6:0]           last_radius_idx;
    reg                 radius_empty;
    
    integer i;

    // Combinationally find the last set bit for radius mode
    always @* begin
        last_radius_idx = 7'd0;
        radius_empty = 1'b1;
        for (i = 0; i < N; i = i + 1) begin
            if (vec_all_reg[i]) begin
                last_radius_idx = i[6:0];
                radius_empty = 1'b0;
            end
        end
    end
    
    reg is_last;
    always @* begin
        if (mode_reg == 1'b0) begin
            is_last = (pos == (k_reg - 1));
        end else begin
            is_last = (pos == last_radius_idx);
        end
    end

    // A beat leaves when it is offered (WAIT_COORD with data, or STREAM) and m_ready is high
    wire offer      = (state == STREAM) || (state == WAIT_COORD && coord_in_valid);
    wire beat_taken = offer && m_ready;

    // Sequential part
    always @(posedge clk) begin
        if (!rst_n) begin
            state       <= IDLE;
            mode_reg    <= 1'b0;
            k_reg       <= {K_W{1'b0}};
            idx_all_reg <= {(N*IDX_W){1'b0}};
            vec_all_reg <= {N{1'b0}};
            pos         <= 7'd0;
            coord_reg   <= {POINT_W{1'b0}};
        end 
        else begin
            state <= next_state;
            
            if (state == IDLE && start && in_valid) begin
                mode_reg    <= mode;
                k_reg       <= ({1'b0, k} > N) ? K_MAX : k;   // at most N results
                idx_all_reg <= idx_all;
                vec_all_reg <= vec_all;
                pos         <= 7'd0;
            end else if (state == SCAN) begin
                pos <= next_pos;
            end else if (beat_taken) begin
                pos <= pos + 7'd1;
            end
            
            if (state == WAIT_COORD && coord_in_valid) begin
                coord_reg <= coord_in;
            end
        end
    end

    reg [7:0] k_reg_extended;
    always @* begin
        k_reg_extended = { {(8-K_W){1'b0}}, k_reg };
    end

    // Next state logic
    always @* begin
        next_state = state;
        next_pos = pos;
        
        case (state)
            IDLE: begin
                if (start && in_valid) begin
                    // kNN goes straight to the first lookup (SCAN would only re-check pos < k);
                    // radius still scans for the first set bit
                    if (mode == 1'b1)
                        next_state = SCAN;
                    else if (k == {K_W{1'b0}})
                        next_state = DONE_ST;
                    else
                        next_state = LOOKUP;
                end
            end
            
            SCAN: begin
                if (mode_reg == 1'b0) begin
                    // kNN mode
                    if ({1'b0, pos} < k_reg_extended) begin
                        next_state = LOOKUP;
                    end else begin
                        next_state = DONE_ST;
                    end
                end else begin
                    // Radius mode
                    if (radius_empty) begin
                        next_state = DONE_ST;
                    end else if (pos < N) begin
                        if (vec_all_reg[pos]) begin
                            next_state = LOOKUP;
                        end else begin
                            next_pos = pos + 7'd1;
                        end
                    end else begin
                        next_state = DONE_ST;
                    end
                end
            end
            
            LOOKUP: begin
                next_state = WAIT_COORD;
            end
            
            // The point is offered on m_data the cycle it arrives from the coordinate buffer. If it is
            // not taken, STREAM holds the copy in coord_reg until m_ready.
            WAIT_COORD, STREAM: begin
                if (state == STREAM || coord_in_valid) begin
                    if (m_ready) begin
                        if (is_last)
                            next_state = DONE_ST;
                        else if (mode_reg == 1'b0)
                            next_state = LOOKUP;     // kNN: next sorted index, no scan needed
                        else
                            next_state = SCAN;       // radius: find the next set bit
                    end else begin
                        next_state = STREAM;
                    end
                end
            end

            DONE_ST: begin
                next_state = IDLE;
            end
            
            default: next_state = IDLE;
        endcase
    end

    // Output logic
    reg [IDX_W-1:0] selected_idx;
    
    always @* begin
        if (mode_reg == 1'b0) begin
            selected_idx = idx_all_reg[pos*IDX_W +: IDX_W];   // indexed select, not a 1000-bit shift
        end else begin
            selected_idx = { {(IDX_W-7){1'b0}}, pos };
        end
    end

    assign rd_en = (state == LOOKUP);
    assign rd_idx = selected_idx;
    
    assign m_valid = offer;
    assign m_data  = (state == WAIT_COORD) ? coord_in : coord_reg;
    assign m_last  = offer ? is_last : 1'b0;
    
    assign done    = (state == DONE_ST);

endmodule
