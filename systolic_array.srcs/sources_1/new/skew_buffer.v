module skew_buffer #(
    parameter N          = 8,
    parameter DATA_WIDTH = 8
)(
    input  wire                      clk,
    input  wire                      rst_n,
    input  wire [N*DATA_WIDTH-1:0]   a_raw,
    input  wire [N*DATA_WIDTH-1:0]   b_raw,
    output wire [N*DATA_WIDTH-1:0]   a_skewed,
    output wire [N*DATA_WIDTH-1:0]   b_skewed
);

// B??c 1: khai báo m?ng shift register
reg [DATA_WIDTH-1:0] a_sr [0:N-1][0:N-2];
reg [DATA_WIDTH-1:0] b_sr [0:N-1][0:N-2];  // ? b?n ?i?n

genvar i, d;
generate
    for (i = 0; i < N; i = i + 1) begin : lane

        // B??c 2: lane 0 - không c?n register, wire th?ng
        if (i == 0) begin
            assign a_skewed[DATA_WIDTH-1:0] = a_raw[DATA_WIDTH-1:0];
            // t??ng t? b_skewed...
            assign b_skewed[DATA_WIDTH-1:0] = b_raw[DATA_WIDTH-1:0];
        end

        // B??c 3: lane i > 0 - c?n i register
        else begin

            // Stage 0: nh?n t? a_raw
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) a_sr[i][0] <= 0;       // ? reset v? gì?
                else        a_sr[i][0] <= a_raw[(i+1)*DATA_WIDTH-1:i*DATA_WIDTH];  // ? unpack lane i
            end

            // Stage 1..i-1: shift t? stage tr??c
            for (d = 1; d < i; d = d + 1) begin : stage
                always @(posedge clk or negedge rst_n) begin
                    if (!rst_n) a_sr[i][d] <= 0;
                    else        a_sr[i][d] <= a_sr[i][d-1];  // ? t? stage nào?
                end
            end

            // Output: l?y t? stage cu?i
            assign a_skewed[(i+1)*DATA_WIDTH-1 : i*DATA_WIDTH] = a_sr[i][i-1];  // ? stage cu?i là index m?y?
        end

    end
endgenerate

endmodule
