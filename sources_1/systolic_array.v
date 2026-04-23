// =============================================================================
// systolic_array.v — N×N Systolic Array Grid
// =============================================================================
// PURPOSE:
//   Instantiates an N×N mesh of pe_cell modules and wires them together so
//   that A values ripple rightward and B values ripple downward, producing
//   an output-stationary matrix multiply over N cycles.
//
// DATA FLOW:
//
//         a_in[0] ──► PE[0][0] ──► PE[0][1] ──► ... ──► PE[0][N-1]
//                        │               │                     │
//         a_in[1] ──► PE[1][0] ──► PE[1][1] ──► ... ──► PE[1][N-1]
//                        │               │                     │
//                       ...             ...                   ...
//         a_in[N-1]──► PE[N-1][0]──► PE[N-1][1]──►...──► PE[N-1][N-1]
//
//   b_in[j] feeds the top of column j; each PE passes b downward.
//   a_in[i] feeds the left of row i;   each PE passes a rightward.
//
//   After N clock cycles of enabled operation, PE[i][j] holds:
//     acc[i][j] = SUM_k( A[i][k] * B[k][j] )   for one N×N tile.
//
// OUTPUT:
//   acc_out is a flat bus [N*N*ACC_WIDTH-1:0] in row-major order:
//     acc_out[ (i*N+j+1)*AW-1 : (i*N+j)*AW ] = PE[i][j].acc
//   The controller reads this bus during the DRAIN/ACCUM phase.
//
// PARAMETERS:
//   N          = 8   (array size; Basys3 has 50 DSP48s — 8×8=64 fits with LUT MACs)
//   DATA_WIDTH = 8
//   ACC_WIDTH  = 32
// =============================================================================

module systolic_array #(
    parameter N          = 8,
    parameter DATA_WIDTH = 8,
    parameter ACC_WIDTH  = 32
)(
    input  wire                          clk,
    input  wire                          rst,
    input  wire                          clear,
    input  wire                          en,
    // A inputs: one per row, fed from the left
    input  wire [N*DATA_WIDTH-1:0]       a_in,
    // B inputs: one per column, fed from the top
    input  wire [N*DATA_WIDTH-1:0]       b_in,
    // Accumulator outputs: one per PE, row-major order
    output wire [N*N*ACC_WIDTH-1:0]      acc_out
);

    // Internal wires for A (horizontal) and B (vertical) propagation
    // a_wire[i][j] is the A value entering column j of row i
    // a_wire[i][0] = a_in[i], a_wire[i][j+1] = a_out of pe[i][j]
    wire [DATA_WIDTH-1:0] a_wire [0:N-1][0:N];
    wire [DATA_WIDTH-1:0] b_wire [0:N][0:N-1];

    genvar i, j;
    generate
        for (i = 0; i < N; i = i + 1) begin : row
            // Connect left boundary to a_in
            assign a_wire[i][0] = a_in[(i+1)*DATA_WIDTH-1 : i*DATA_WIDTH];

            for (j = 0; j < N; j = j + 1) begin : col
                // Connect top boundary to b_in
                if (i == 0)
                    assign b_wire[0][j] = b_in[(j+1)*DATA_WIDTH-1 : j*DATA_WIDTH];

                pe_cell #(
                    .DATA_WIDTH(DATA_WIDTH),
                    .ACC_WIDTH (ACC_WIDTH)
                ) pe (
                    .clk   (clk),
                    .rst   (rst),
                    .clear (clear),
                    .en    (en),
                    .a_in  (a_wire[i][j]),
                    .b_in  (b_wire[i][j]),
                    .a_out (a_wire[i][j+1]),
                    .b_out (b_wire[i+1][j]),
                    .acc   (acc_out[(i*N+j+1)*ACC_WIDTH-1 : (i*N+j)*ACC_WIDTH])
                );
            end
        end
    endgenerate

endmodule
