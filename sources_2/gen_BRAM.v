// bram_sdp.v — Simple Dual Port BRAM
// Dùng parameters để tái sử dụng cho A, B, C
module bram_sdp #(
    parameter DATA_WIDTH = 8,
    parameter DEPTH      = 768,
    parameter ADDR_WIDTH = 10
)(
    input                    clk,
    
    // Write port
    input                    wr_en,
    input  [ADDR_WIDTH-1:0]  wr_addr,
    input  [DATA_WIDTH-1:0]  wr_data,
    
    // Read port
    input  [ADDR_WIDTH-1:0]  rd_addr,
    output reg [DATA_WIDTH-1:0] rd_data  // registered → BRAM inference
);

    // Memory array
    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    // Write logic
    always @(posedge clk) begin
        if (wr_en)
            mem[wr_addr] <= wr_data;
    end

    // Read logic — synchronous để Vivado infer BRAM
    always @(posedge clk) begin
        rd_data <= mem[rd_addr];
    end

endmodule