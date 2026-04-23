// =============================================================
// skew_buffer.v — Input Skew Buffer (A channel only)
// =============================================================
// PURPOSE:
//   A[i][k] phải gặp B[k][j] tại PE[i][j] cùng 1 cycle.
//   A đi ngang qua array mất j hops — nên lane i phải delay i cycles
//   để bù cho việc B mất i hops dọc xuống.
//
//   B KHÔNG cần skew ở đây vì đã được pre-skew trên ARM
//   trước khi ghi vào DDR3 → DMA stream thẳng vào b_in.
//
// DELAY PER LANE:
//   Lane 0: 0 cycle  (wire thẳng)
//   Lane 1: 1 cycle  (1 flip-flop)
//   Lane 2: 2 cycles (2 flip-flops)
//   ...
//   Lane N-1: N-1 cycles (N-1 flip-flops)
//
// TOTAL FF: 0+1+2+...+(N-1) = N(N-1)/2 = 28 FF for N=8
//
// WIDTH:
//   a_raw / a_skewed = N × DATA_WIDTH = 64 bit (packed)
//   Lane i = bits [(i+1)*DW-1 : i*DW]
//
// PARAMETERS:
//   N          = 8  (systolic array size)
//   DATA_WIDTH = 8  (INT8)
// =============================================================

module skew_buffer #(
    parameter N          = 8,
    parameter DATA_WIDTH = 8
)(
    input  wire                    clk,
    input  wire                    rst_n,

    // A channel only — từ BRAM A
    input  wire [N*DATA_WIDTH-1:0] a_raw,
    output wire [N*DATA_WIDTH-1:0] a_skewed
);

    // ── Shift register storage ────────────────────────────────
    // sr[i][d]: lane i, stage d (d = 0..i-1)
    // Lane 0 không cần register — wire thẳng
    // Lane i cần i flip-flop
    reg [DATA_WIDTH-1:0] sr [1:N-1][0:N-2];

    genvar i, d;

    generate
        for (i = 0; i < N; i = i + 1) begin : gen_lane

            if (i == 0) begin : lane0
                // Lane 0: zero delay — wire thẳng
                assign a_skewed[DATA_WIDTH-1:0] = a_raw[DATA_WIDTH-1:0];

            end else begin : lane_i
                // Stage 0: sample từ a_raw
                always @(posedge clk) begin
                    if (!rst_n)
                        sr[i][0] <= {DATA_WIDTH{1'b0}};
                    else
                        sr[i][0] <= a_raw[(i+1)*DATA_WIDTH-1 : i*DATA_WIDTH];
                end

                // Stage 1..i-1: cascade
                for (d = 1; d < i; d = d + 1) begin : stage
                    always @(posedge clk) begin
                        if (!rst_n)
                            sr[i][d] <= {DATA_WIDTH{1'b0}};
                        else
                            sr[i][d] <= sr[i][d-1];
                    end
                end

                // Output: stage i-1
                assign a_skewed[(i+1)*DATA_WIDTH-1 : i*DATA_WIDTH] = sr[i][i-1];
            end
        end
    endgenerate

endmodule