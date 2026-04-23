module skew_buffer #(
    parameter N          = 8,
    parameter DATA_WIDTH = 8
)(
    input                   clk, rst,
    input  [DATA_WIDTH-1:0] data_in  [0:N-1],
    output [DATA_WIDTH-1:0] data_out [0:N-1]
);

    reg [DATA_WIDTH-1:0] shift_reg [0:N-1][0:N-1];
    integer k;

    genvar i;
    generate
        for (i = 0; i < N; i = i + 1) begin : row
            if (i == 0) begin
                // row 0: no delay needed
                assign data_out[0] = data_in[0];
            end else begin
                always @(posedge clk) begin
                    if (rst) begin
                        for (k = 0; k < i; k = k + 1)
                            shift_reg[i][k] <= 0;
                    end else begin
                        shift_reg[i][0] <= data_in[i];
                        for (k = 1; k < i; k = k + 1)
                            shift_reg[i][k] <= shift_reg[i][k-1];
                    end
                end
                assign data_out[i] = shift_reg[i][i-1];
            end
        end
    endgenerate

endmodule