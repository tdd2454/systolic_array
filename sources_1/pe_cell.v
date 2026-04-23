// =============================================================================
// pe_cell.v — Processing Element (PE)
// =============================================================================
// PURPOSE:
//   Single MAC unit that forms one node of the systolic array.
//   On every enabled clock cycle it computes:  acc += a_in * b_in
//
// DATA FLOW:
//   Horizontal (A stream) — activation values travel LEFT → RIGHT
//     a_in  : arrives from the left (or from the skew buffer for column 0)
//     a_out : forwarded one column to the right, registered (1-cycle latency)
//
//   Vertical (B stream) — weight values travel TOP → BOTTOM
//     b_in  : arrives from above (or from the skew buffer for row 0)
//     b_out : forwarded one row downward, registered (1-cycle latency)
//
//   Accumulator
//     acc   : grows over K cycles (one dot-product step per cycle).
//             Reset to 0 when the parent systolic_array asserts rst=1 (LOAD state).
//             Read out by the controller after the DRAIN phase.
//
// CONTROL SIGNALS:
//   rst : synchronous active-high clear — zeroes acc, a_out, b_out
//   en  : clock enable — computation only proceeds when high (RUN / LOAD states)
//
// PARAMETERS:
//   DATA_WIDTH = 8   (INT8 inputs, maps to DSP48 A/B ports on Artix-7)
//   ACC_WIDTH  = 32  (wide accumulator to avoid overflow over 768 steps)
// =============================================================================

module pe_cell #(
    parameter DATA_WIDTH = 8,
    parameter ACC_WIDTH  = 32
)(
    input  wire                  clk,
    input  wire                  rst,
    input  wire                  clear,
    input  wire                  en,
    input  wire signed [DATA_WIDTH-1:0] a_in,
    input  wire signed [DATA_WIDTH-1:0] b_in,
    output reg  signed [DATA_WIDTH-1:0] a_out,
    output reg  signed [DATA_WIDTH-1:0] b_out,
    output reg  signed [ACC_WIDTH-1:0]  acc
);

    always @(posedge clk) begin
        if (rst) begin
            acc   <= 0;
            a_out <= 0;
            b_out <= 0;
        end else if (clear) begin
            acc   <= 0;
            a_out <= 0;
            b_out <= 0;
        end else if (en) begin
            acc   <= acc + a_in * b_in;
            a_out <= a_in;
            b_out <= b_in;
        end
    end
endmodule
