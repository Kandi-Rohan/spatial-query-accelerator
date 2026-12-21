# FPGA Accelerator for 3D kNN and Radius Search

The Verilog design processes batches of 125 candidate points and returns the nearest neighbors or the points within a radius of a reference point.

## Design

The top module is `knn_accelerator_top`. It accepts signed 16-bit x, y, and z coordinates, computes squared Euclidean distances in a three-stage pipeline, and buffers candidate coordinates for the output stage.

- **kNN** uses a folded bitonic sorter with 64 reused compare-and-swap units. The sorter orders the candidate distances in a 128-entry network. The output stage returns the nearest valid candidates in distance order.
- **Radius search** compares each squared distance with an inclusive squared-radius threshold.
- **Results** are 48-bit coordinate triples sent on a valid/ready stream. `m_last` marks the final result, and `done` signals query completion, including queries with zero results.

The reported standalone Vivado implementation met timing at **100 MHz** on the Zynq UltraScale+ XCZU7EV. An eight-neighbor query takes **190 cycles (1.90 µs)** from `start` to `done` with candidates supplied every cycle and the output continuously ready.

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
