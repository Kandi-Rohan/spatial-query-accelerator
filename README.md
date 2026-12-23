# FPGA Accelerator for 3D kNN and Radius Search

The Verilog design processes batches of 125 candidate points and returns the nearest neighbors or the points within a radius of a reference point.

## Design

The top module is `knn_accelerator_top`. It accepts signed 16-bit x, y, and z coordinates, computes squared Euclidean distances in a three-stage pipeline, and buffers candidate coordinates for the output stage.

- **kNN** ranks candidate distances with a folded bitonic sorter and returns the nearest valid points in distance order.
- **Radius search** compares each squared distance with an inclusive squared-radius threshold.
- **Results** are 48-bit coordinate triples sent on a valid/ready stream. `m_last` marks the final result, and `done` signals query completion, including queries with zero results.

## RTL optimizations

- **Folded sorter.** Reuses 64 compare-and-swap units across the 128-entry bitonic schedule. Loading values directly in shuffled order skips six shuffle-only cycles. The final merge runs inside [`sort_engine.v`](rtl/sort_engine.v).
- **Distance pipeline and control.** Combining the final sum and empty-slot selection cuts the pipeline to three stages while sustaining one candidate per clock. Starting downstream blocks as soon as their inputs are ready removes three one-cycle FSM states.
- **kNN output.** The output stage skips the radius scan and offers each coordinate as soon as it arrives from the buffer. This takes two cycles per result when the receiver is ready.

The reported standalone Vivado implementation met timing at **100 MHz** on the Zynq UltraScale+ XCZU7EV. For an eight-neighbor query with candidates fed every cycle and the output continuously ready, latency fell from **216 to 190 cycles** from `start` to `done`. That is **12% lower latency**, or **1.90 µs** at 100 MHz.

## Architecture

![RTL architecture for the kNN and radius search accelerator](docs/architecture.png)

## Run the tests

Install Icarus Verilog (`iverilog` and `vvp`), then run from a Bash shell such as Git Bash on Windows.

```sh
bash run_tests.sh
```

The nine self-checking testbenches cover the individual RTL blocks and the end-to-end kNN and radius modes.

- `rtl/` contains the synthesizable Verilog.
- `tb/` contains the simulation testbenches.
