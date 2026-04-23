// =============================================================================
// systolic_top.v — Zybo Z7, Vivado AXI wrapper version
// =============================================================================
module systolic_top #(
    parameter N     = 8,
    parameter K     = 768,
    parameter N_MAT = 768,
    parameter DW    = 8,
    parameter AW    = 32
)(
    input  wire clk,
    input  wire rst_n,

    // Control (from Vivado AXI wrapper — slv_reg)
    input  wire        start_in,
    output wire        done_out,

    // DMA → BRAM A (activation, write once)
    input  wire                       dma_a_wr_en,
    input  wire [$clog2(128)-1:0]    dma_a_wr_addr,  // 7 bit
    input  wire [N*DW-1:0]           dma_a_wr_data,

    // DMA → BRAM B (weight, ping-pong)
    input  wire                       dma_b_wr_en,
    input  wire [$clog2(1024)-1:0]   dma_b_wr_addr,  // 10 bit offset dalam bank
    input  wire [N*DW-1:0]           dma_b_wr_data,

    // ARM ← BRAM C (result)
    input  wire                       arm_rd_en,
    input  wire [$clog2(N_MAT)-1:0] arm_rd_addr,    // 10 bit
    output wire [AW-1:0]             arm_rd_data
);

    localparam K_TILES = K / N;   // 96

    // ── Internal wires ───────────────────────────────────────
    wire                        en, clear, done, done_tile;
    wire [N*DW-1:0]             a_skewed;
    wire [N*N*AW-1:0]           acc_out;

    // BRAM A
    wire [$clog2(K_TILES)-1:0]  ctrl_rd_addr_a;   // 7 bit = tk
    wire [N*DW-1:0]             bram_a_rd_data;

    // BRAM B ping-pong
    wire [$clog2(K)-1:0]         ctrl_rd_addr_b;   // 3 bit = run_cnt
    wire [N*DW-1:0]             bram_b_rd_data;
    reg                         ping_pong_sel;

    // BRAM C
    wire [$clog2(N_MAT)-1:0]   ctrl_rd_addr_c;   // 10 bit
    wire [$clog2(N_MAT)-1:0]   ctrl_wr_addr_c;
    wire                        ctrl_wr_en_c;
    wire [AW-1:0]               ctrl_wr_data_c;
    wire [AW-1:0]               bram_c_rd_data;

    // ── done_ack: auto 1 cycle sau done ─────────────────────
    reg done_d;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) done_d <= 0;
        else        done_d <= done;
    wire done_ack = done && !done_d;
    assign done_out = done;

    // ── Ping-pong flip on done_tile ──────────────────────────
    always @(posedge clk or negedge rst_n)
        if (!rst_n)        ping_pong_sel <= 0;
        else if (done_tile) ping_pong_sel <= ~ping_pong_sel;

    // ── Controller ───────────────────────────────────────────
    controller #(.N(N),.K(K),.N_MAT(N_MAT),.DW(DW),.AW(AW)) ctrl (
        .clk       (clk),       .rst_n     (rst_n),
        .start     (start_in),  .done_ack  (done_ack),
        .done      (done),      .done_tile (done_tile),
        .en        (en),        .clear     (clear),
        .rd_addr_a (ctrl_rd_addr_a),
        .rd_addr_b (ctrl_rd_addr_b),
        .rd_addr_c (ctrl_rd_addr_c),
        .wr_addr_c (ctrl_wr_addr_c),
        .wr_en_c   (ctrl_wr_en_c),
        .wr_data_c (ctrl_wr_data_c),
        .rd_data_c (bram_c_rd_data),
        .acc_out   (acc_out)
    );

    // ── Skew buffer (A only) ─────────────────────────────────
    skew_buffer #(.N(N),.DATA_WIDTH(DW)) sb (
        .clk(clk), .rst_n(rst_n),
        .a_raw(bram_a_rd_data),
        .a_skewed(a_skewed)
    );

    // ── Systolic array ───────────────────────────────────────
    systolic_array #(.N(N), .DATA_WIDTH(DW), .ACC_WIDTH(AW)) sa (
        .clk(clk), .rst(~rst_n | clear),
        .en(en), .clear(clear),
        .a_in(a_skewed),
        .b_in(bram_b_rd_data),
        .acc_out(acc_out)
    );

    // ── BRAM A: activation (64-bit × 128) ───────────────────
    bram_sdp #(.DATA_WIDTH(N*DW),.DEPTH(128)) bram_a (
        .clk(clk),
        .wr_en(dma_a_wr_en), .wr_addr(dma_a_wr_addr), .wr_data(dma_a_wr_data),
        .rd_en(1'b1) /* always enabled for controller read */,
        .rd_addr(ctrl_rd_addr_a),
        .rd_data(bram_a_rd_data)
    );

    // ── BRAM B: weight ping-pong (64-bit × 2048) ────────────
    // wr_addr[10:0] = {~ping_pong_sel, dma_b_wr_addr[9:0]}
    // rd_addr[10:0] = { ping_pong_sel, ctrl_rd_addr_b[2:0] + tk_offset }
    // Đơn giản: controller tính rd_addr_b = tk*N + run_cnt (offset trong bank)
    bram_sdp #(.DATA_WIDTH(N*DW),.DEPTH(2048)) bram_b (
        .clk(clk),
        .wr_en(dma_b_wr_en),
        .wr_addr({~ping_pong_sel, dma_b_wr_addr}),    // 11 bit
        .wr_data(dma_b_wr_data),
        .rd_en(1'b1) /* always enabled for controller read */,
        .rd_addr({ping_pong_sel, ctrl_rd_addr_b[9:0]}),   // controller tính offset
        .rd_data(bram_b_rd_data)
    );

    // ── BRAM C: result (32-bit × 768) ───────────────────────
    bram_c #(.N_MAT(N_MAT),.AW(AW)) bram_c_inst (
        .clk(clk),
        .wr_en(ctrl_wr_en_c), .wr_addr(ctrl_wr_addr_c), .wr_data(ctrl_wr_data_c),
        .rd_addr(ctrl_rd_addr_c),   .rd_data(bram_c_rd_data),
        .arm_rd_en(arm_rd_en), .arm_rd_addr(arm_rd_addr), .arm_rd_data(arm_rd_data)
    );

endmodule