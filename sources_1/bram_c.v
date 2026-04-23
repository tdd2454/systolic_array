// =============================================================
// bram_c.v — Output (C-matrix) BRAM with Dual Read Ports
//
// Stores the N_MAT accumulated 32-bit results produced by the
// systolic array.  Two independent read paths share one write
// port:
//
//   Port 1 (controller, ACCUM state)
//     wr_en / wr_addr / wr_data — synchronous write
//     rd_addr / rd_data         — synchronous read (no enable
//                                 gate; always-active for
//                                 read-modify-write accumulation)
//
//   Port 2 (ARM / AXI, after DONE)
//     arm_rd_en / arm_rd_addr / arm_rd_data — gated synchronous
//                                 read; exposes results to the
//                                 host without stalling the
//                                 controller pipeline
//
// The (* ram_style = "block" *) attribute forces Vivado to map
// this memory to physical Block RAM (RAMB18/36) rather than
// distributed LUT-RAM.  On the Basys3 (xc7a35t) with only
// 33 K LUTs, this is essential for large result buffers.
//
// Parameters
//   N_MAT  — number of result elements (default 768, e.g. 32×24)
//   AW     — accumulator / data width in bits (default 32)
// =============================================================
module bram_c #(
    parameter N_MAT = 768,
    parameter AW    = 32
)(
    input  wire                       clk,

    // Write + Read port 1 — controller (ACCUM state)
    input  wire                       wr_en,
    input  wire [$clog2(N_MAT)-1:0]  wr_addr,
    input  wire [AW-1:0]             wr_data,
    input  wire [$clog2(N_MAT)-1:0]  rd_addr,    // đọc partial sum
    output reg  [AW-1:0]             rd_data,

    // Read port 2 — ARM (sau DONE)
    input  wire                       arm_rd_en,
    input  wire [$clog2(N_MAT)-1:0]  arm_rd_addr,
    output reg  [AW-1:0]             arm_rd_data
);
    (* ram_style = "block" *)
    reg [AW-1:0] mem [0:N_MAT-1];

    // Write
    always @(posedge clk)
        if (wr_en) mem[wr_addr] <= wr_data;

    // Read port 1: controller partial sum
    always @(posedge clk)
        rd_data <= mem[rd_addr];

    // Read port 2: ARM result — dùng port B của BRAM vật lý
    always @(posedge clk)
        if (arm_rd_en)
            arm_rd_data <= mem[arm_rd_addr];

endmodule
