// =============================================================================
// Module: pe (Processing Element)
// Description:
//   A single processing element (PE) for use in a weight-stationary or
//   output-stationary systolic array. Each PE performs one multiply-accumulate
//   (MAC) operation per clock cycle and forwards its inputs to its right and
//   bottom neighbours.
//
// Dataflow:
//   - On every rising clock edge (when rst = 0):
//       acc   <= acc + (a_in * b_in)   // accumulate partial product
//       a_out <= a_in                  // pass A value to the right neighbour
//       b_out <= b_in                  // pass B value to the bottom neighbour
//   - On reset (rst = 1): acc, a_out, b_out are cleared to 0.
//
//   One-cycle latency is introduced on both data paths (a and b) by the
//   registered pass-through, so adjacent PEs in the same row/column see the
//   same datum on consecutive cycles — this is the pipelining that makes the
//   systolic structure work.
//
// Port summary:
//   clk       : system clock (rising-edge triggered)
//   rst       : synchronous active-high reset
//   a_in      : DATA_WIDTH-bit operand from the left (row-wise data)
//   b_in      : DATA_WIDTH-bit operand from above (column-wise data)
//   a_out     : a_in registered by one cycle, sent to right neighbour
//   b_out     : b_in registered by one cycle, sent to bottom neighbour
//   acc       : ACC_WIDTH-bit running accumulator ( = sum of a*b products )
//
// Parameters:
//   DATA_WIDTH : bit-width of input operands (default 8)
//   N          : array dimension, used to size acc to prevent overflow
//   ACC_WIDTH  : DATA_WIDTH*2 + clog2(N) — wide enough to hold N products
// =============================================================================
module pe #(
    parameter DATA_WIDTH = 8,
    parameter N          = 8,
    parameter ACC_WIDTH  = DATA_WIDTH*2 + $clog2(N)
)(
    input                        clk,
    input                        rst,
    input  [DATA_WIDTH-1:0]      a_in,
    input  [DATA_WIDTH-1:0]      b_in,
    output reg [DATA_WIDTH-1:0]  a_out,  // fix 1
    output reg [DATA_WIDTH-1:0]  b_out,  // fix 2
    output reg [ACC_WIDTH-1:0]   acc     // fix 3
);

    always @(posedge clk) begin
        if (rst) begin          // fix 4 - begin/end
            acc     <= 0;
            a_out   <= 0;
            b_out   <= 0;
        end else begin
            acc     <= acc + a_in*b_in;
            a_out   <= a_in;
            b_out   <= b_in;
        end
    end

endmodule