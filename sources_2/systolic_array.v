// =============================================================================
// Module: systolic_array
// Description:
//   An N×N output-stationary systolic array that computes the matrix product
//   C = A × B where A and B are N×N matrices of DATA_WIDTH-bit integers.
//   The array is built from N² identical `pe` (processing element) instances
//   arranged in a 2-D grid.
//
// Dataflow:
//   1. Input injection (skewed externally before reaching this module):
//        A values  : a_in[0..N-1] are fed into the LEFT  edge of each row i.
//        B values  : b_in[0..N-1] are fed into the TOP   edge of each column j.
//
//   2. Propagation through the grid (each step = 1 clock cycle):
//        A travels RIGHT  : a_wire[i][j] -> PE(i,j) -> a_wire[i][j+1]
//        B travels DOWN   : b_wire[i][j] -> PE(i,j) -> b_wire[i+1][j]
//
//   3. Accumulation (inside each PE):
//        c_out[i][j] accumulates (a_wire[i][j] * b_wire[i][j]) every cycle.
//        After N cycles of valid data the PE holds the dot product of row i of
//        A and column j of B, i.e. C[i][j] = Σ_k A[i][k] * B[k][j].
//
//   Diagram (N=3, arrows show data direction):
//
//        a_in[0] →  PE(0,0) →  PE(0,1) →  PE(0,2) → (discarded)
//                      ↓           ↓           ↓
//        a_in[1] →  PE(1,0) →  PE(1,1) →  PE(1,2) → (discarded)
//                      ↓           ↓           ↓
//        a_in[2] →  PE(2,0) →  PE(2,1) →  PE(2,2) → (discarded)
//                      ↓           ↓           ↓
//                  (discarded) (discarded) (discarded)
//
//        b_in[0..2] feed the top row (b_wire[0][0..2]) downward.
//
// Port summary:
//   clk           : system clock
//   rst           : synchronous active-high reset (propagated to all PEs)
//   a_in[0:N-1]   : one DATA_WIDTH-bit A-matrix value per row (left boundary)
//   b_in[0:N-1]   : one DATA_WIDTH-bit B-matrix value per column (top boundary)
//   c_out[i][j]   : ACC_WIDTH-bit accumulated result for C[i][j]
//
// Parameters:
//   N          : array dimension (default 8) — produces N² PEs
//   DATA_WIDTH : operand width in bits (default 8)
//   ACC_WIDTH  : accumulator width, auto-sized to DATA_WIDTH*2 + clog2(N)
// =============================================================================
module systolic_array #(
    parameter N          = 8,
    parameter DATA_WIDTH = 8,
    parameter ACC_WIDTH  = DATA_WIDTH*2 + $clog2(N)
)(
    input                   clk, rst,
    input  [DATA_WIDTH-1:0] a_in  [0:N-1],
    input  [DATA_WIDTH-1:0] b_in  [0:N-1],
    output [ACC_WIDTH-1:0]  c_out [0:N-1][0:N-1]
);

    wire [DATA_WIDTH-1:0] a_wire [0:N-1][0:N];
    wire [DATA_WIDTH-1:0] b_wire [0:N][0:N-1];

    // Loop 1: connect A inputs to left boundary
    // a_wire[i][0] = a_in[i]  for i = 0..N-1

    genvar i, j;
    generate
        for (i = 0; i < N; i = i + 1) begin : connect_a
            assign a_wire[i][0] = a_in[i];
        end
    endgenerate

    // Loop 2: connect B inputs to top boundary
    // b_wire[0][j] = b_in[j]  for j = 0..N-1

    generate
        for (j = 0; j < N; j = j + 1) begin : connect_b
            assign b_wire[0][j] = b_in[j];
        end
    endgenerate

    generate
        for (i = 0; i < N; i = i + 1) begin : row
            for (j = 0; j < N; j = j + 1) begin : col

                pe #(
                    .DATA_WIDTH(DATA_WIDTH),
                    .N(N),
                    .ACC_WIDTH(ACC_WIDTH)
                ) pe_inst (
                    .clk    (clk),
                    .rst    (rst),
                    .a_in   (a_wire[i][j]),      
                    .b_in   (b_wire[i][j]),      
                    .a_out  (a_wire[i][j+1]),      
                    .b_out  (b_wire[i+1][j]), 
                    .acc    (c_out[i][j])
                );

            end
        end
    endgenerate

endmodule    