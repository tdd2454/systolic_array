// =============================================================
// bram_sdp.v — Generic Simple Dual-Port (SDP) BRAM
//
// A fully parameterized Block RAM wrapper with one write port
// (Port A) and one independent read port (Port B).  Intended
// for storing input matrices A and B that are loaded by the
// DMA / AXI-Lite interface and consumed by the systolic array
// or skew buffers.
//
//   Port A (write)
//     wr_en / wr_addr / wr_data — synchronous write; active
//                                 only when wr_en is asserted
//
//   Port B (read)
//     rd_en / rd_addr / rd_data — synchronous read with output
//                                 register; one-cycle latency
//                                 after rd_en is asserted
//
// Address width is derived automatically via $clog2(DEPTH) so
// the module adapts to any power-of-two or non-power-of-two
// depth without manual recalculation.
//
// The (* ram_style = "block" *) attribute forces Vivado to
// infer physical Block RAM (RAMB18/36) rather than distributed
// LUT-RAM, preserving LUT resources on the Basys3 (xc7a35t).
//
// Parameters
//   DATA_WIDTH — bit-width of each memory word (default 64)
//   DEPTH      — number of addressable words   (default 2048)
// =============================================================
module bram_sdp #(
    parameter DATA_WIDTH = 64,   // Bề rộng 1 hàng dữ liệu
    parameter DEPTH      = 2048  // Số lượng hàng (Chiều sâu)
)(
    input  wire                      clk,

    // -- Write port (Port A) --
    input  wire                      wr_en,
    input  wire [$clog2(DEPTH)-1:0]  wr_addr, // Tự động tính số bit địa chỉ
    input  wire [DATA_WIDTH-1:0]     wr_data,

    // -- Read port (Port B) --
    input  wire                      rd_en,
    input  wire [$clog2(DEPTH)-1:0]  rd_addr,
    output reg  [DATA_WIDTH-1:0]     rd_data
);

    // Ép Vivado bắt buộc dùng Block RAM vật lý
    (* ram_style = "block" *) reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    // Write port
    always @(posedge clk) begin
        if (wr_en) begin
            mem[wr_addr] <= wr_data;
        end
    end

    // Read port
    always @(posedge clk) begin
        if (rd_en) begin
            rd_data <= mem[rd_addr];
        end
    end

endmodule
