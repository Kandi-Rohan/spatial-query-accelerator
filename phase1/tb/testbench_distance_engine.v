// Testbench for distance_engine. It latches a reference point and streams 125 candidates with
// patterned coordinates, several of them negative. Three entries are special cases: the worked
// example from the algorithm note (distance 25), an empty candidate (DIST_MAX) and a candidate
// equal to the reference (distance 0). Every output is compared with a squared distance computed
// in the testbench. It also checks that done is asserted after the last result.

`timescale 1ns/1ps

module tb_distance_engine;

reg clk;            // similar to distance engine but testbench is going to drive these signals hence reg
reg rst_n;
reg start;

reg signed [15:0] ref_x;            // for driving the reference point
reg signed [15:0] ref_y;
reg signed [15:0] ref_z;

reg in_valid;
reg signed [15:0] in_x;     // input signals
reg signed [15:0] in_y;
reg signed [15:0] in_z;
reg in_empty;

wire [35:0] out_dist;           // not reg as module generates them not the testbench
wire out_valid;                 // testbench only observes them
wire done;

reg signed [15:0] test_x [0:124];           // storage for 125 test candidates
reg signed [15:0] test_y [0:124];
reg signed [15:0] test_z [0:124];
reg test_empty [0:124];         // whether each candidate is empty or not

reg [35:0] expected [0:124];            // to store the expected answer

integer i;          // variables for simulation
integer output_index;           // tracks which result we are checking
integer errors;         // number of mismatches

reg signed [31:0] dx;           // to calculate the expected answer
reg signed [31:0] dy;
reg signed [31:0] dz;
reg [63:0] temp_distance;           // 64 bits to give itself extra room while performing arithmetic ops

distance_engine dut (           // instantiation of distance_engine
    .clk(clk),
    .rst_n(rst_n),
    .start(start),

    // connecting the DUTs ports to the testbenchs signals
    .ref_x(ref_x),
    .ref_y(ref_y),
    .ref_z(ref_z),

    .in_valid(in_valid),
    .in_x(in_x),
    .in_y(in_y),
    .in_z(in_z),
    .in_empty(in_empty),

    .out_dist(out_dist),
    .out_valid(out_valid),
    .done(done)
);

always #5 clk = ~clk;           // 10 ns clock period

// Output monitor: compares every valid result with the expected value and counts errors
always @(posedge clk)
begin
    #1;

    if (out_valid)
    begin
        if (output_index < 125)
        begin
            if (out_dist !== expected[output_index])            // !== for strict mismatch checking
            begin
                $display(
                    "FAIL output=%0d expected=%0d got=%0d",
                    output_index,
                    expected[output_index],
                    out_dist
                );

                errors = errors + 1;            // increment in number of errors
            end
            else
            begin
                $display(
                    "PASS output=%0d value=%0d",
                    output_index,
                    out_dist
                );
            end

            output_index = output_index + 1;
        end
        else
        begin
            $display(
                "FAIL extra output received got=%0d",           // if output_index crosses 124
                out_dist
            );

            errors = errors + 1;
        end
    end
end

initial
begin
    clk = 0;
    rst_n = 0;          // reset
    start = 0;

    ref_x = 0;          // initializing reference coords
    ref_y = 0;
    ref_z = 0;

    in_valid = 0;           // giving everything a known initial value
    in_x = 0;
    in_y = 0;
    in_z = 0;
    in_empty = 0;

    output_index = 0;           // to initialise testbench bookkeeping
    errors = 0;

    #20;            // wait 20 ns

    rst_n = 1;          // reset stops

    ref_x = 16'sd10;            // reference is (10, 20, 5)
    ref_y = 16'sd20;
    ref_z = 16'sd5;

    for (i = 0; i < 125; i = i + 1)
    begin
        test_x[i] = 16'sd10 + i;                // generating x,y,z coordinates for 125 candidates
        test_y[i] = 16'sd20 - i;
        test_z[i] = 16'sd5 + i;

        test_empty[i] = 0;          // initially mark every candidate as non empty

        dx = ref_x - test_x[i];
        dy = ref_y - test_y[i];
        dz = ref_z - test_z[i];

        temp_distance = dx * dx + dy * dy + dz * dz;            // calculate the expected distance

        expected[i] = temp_distance[35:0];          // store the desired 36 bits
    end

    test_x[0] = 16'sd13;            // override candidate 0 (normal test)
    test_y[0] = 16'sd24;
    test_z[0] = 16'sd5;
    expected[0] = 36'd25;

    test_empty[1] = 1;              // candidate 1 is empty (empty test)
    expected[1] = 36'hFFFFFFFFF;

    test_x[2] = 16'sd10;            // candidate 2 is reference point (zero test)
    test_y[2] = 16'sd20;
    test_z[2] = 16'sd5;
    test_empty[2] = 0;
    expected[2] = 36'd0;

    @(negedge clk);

    start = 1;

    @(posedge clk);

    @(negedge clk);

    start = 0;          // as start is a one cycle pulse

    for (i = 0; i < 125; i = i + 1)     // feed the 125 inputs
    begin
        @(negedge clk);         // as the DUT processes info on rising edge so we wait for signals to stabilise

        in_valid = 1;
        in_x = test_x[i];           // feeding candidate i to the DUTs ports
        in_y = test_y[i];
        in_z = test_z[i];
        in_empty = test_empty[i];
    end

    @(negedge clk);

    in_valid = 0;           // no more candidates
    in_empty = 0;

    // wait until the DUT says done
    wait (done);

    #1;

    $display("DONE!!");

    // check if all 125 streamed outputs were received

    if (output_index != 125)            // check if we received all 125 outputs
    begin
        $display(
            "FAIL expected 125 outputs but received %0d",
            output_index
        );

        errors = errors + 1;
    end

    if (errors == 0)
        $display("ALL TESTS PASSED");           // if success
    else
        $display(
            "TEST FAILED errors=%0d",
            errors
        );

    $finish;

end

endmodule
