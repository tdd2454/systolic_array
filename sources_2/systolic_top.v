module systolic_top #(
    parameter N          = 8,
    parameter DATA_WIDTH = 8,
    parameter ACC_WIDTH  = 24,
    parameter NUM_TILES  = 96,
    parameter NUM_CHUNKS = 96
)(
    input  clk, rst,
    input  [63:0] s_axis_tdata,
    input         s_axis_tvalid,
    input         s_axis_tlast,
    output        s_axis_tready,
    output [63:0] m_axis_tdata,
    output        m_axis_tvalid,
    output        m_axis_tlast,
    input         m_axis_tready
);

    // ── BRAM_A wires ──────────────────────────
    wire [63:0] bram_a_wr_data;
    wire [6:0]  bram_a_wr_addr;
    wire        bram_a_wr_en;
    wire [6:0]  bram_a_rd_addr;
    wire [63:0] bram_a_rd_data;

    // ── BRAM_B wires ──────────────────────────
    wire [63:0] bram_b_wr_data;
    wire [2:0]  bram_b_wr_addr;
    wire        bram_b_wr_en;
    wire [2:0]  bram_b_rd_addr;
    wire [63:0] bram_b_rd_data;

    // ── BRAM_C wires ──────────────────────────
    wire [23:0] bram_c_rd_data [0:7];
    wire [6:0]  bram_c_wr_addr;
    wire        bram_c_wr_en;
    wire [6:0]  bram_c_rd_addr;

    // ── Systolic array wires ──────────────────
    wire [ACC_WIDTH-1:0] c_out [0:N-1][0:N-1];
    wire rst_array;

    // ── Skew buffer wires ─────────────────────
    wire [DATA_WIDTH-1:0] a_skew_in [0:N-1];
    wire [DATA_WIDTH-1:0] b_skew_in [0:N-1];
    wire [DATA_WIDTH-1:0] a_skewed  [0:N-1];
    wire [DATA_WIDTH-1:0] b_skewed  [0:N-1];

    // ── BRAM_A ────────────────────────────────
    bram_sdp #(
        .DATA_WIDTH (64),
        .DEPTH      (96),
        .ADDR_WIDTH (7)
    ) bram_a_inst (
        .clk     (clk),
        .wr_en   (bram_a_wr_en),
        .wr_addr (bram_a_wr_addr),
        .wr_data (bram_a_wr_data),
        .rd_addr (bram_a_rd_addr),
        .rd_data (bram_a_rd_data)
    );

    // ── BRAM_B ────────────────────────────────
    bram_sdp #(
        .DATA_WIDTH (64),
        .DEPTH      (8),
        .ADDR_WIDTH (3)
    ) bram_b_inst (
        .clk     (clk),
        .wr_en   (bram_b_wr_en),
        .wr_addr (bram_b_wr_addr),
        .wr_data (bram_b_wr_data),
        .rd_addr (bram_b_rd_addr),
        .rd_data (bram_b_rd_data)
    );

    // ── BRAM_C × 8 ───────────────────────────
    genvar i;
    generate
        for (i = 0; i < N; i = i + 1) begin : bram_c_array
            bram_sdp #(
                .DATA_WIDTH (24),
                .DEPTH      (96),
                .ADDR_WIDTH (7)
            ) bram_c_inst (
                .clk     (clk),
                .wr_en   (bram_c_wr_en),
                .wr_addr (bram_c_wr_addr),
                .wr_data (c_out[0][i][23:0]),
                .rd_addr (bram_c_rd_addr),
                .rd_data (bram_c_rd_data[i])
            );
        end
    endgenerate

    // ── Split BRAM → skew inputs ──────────────
    genvar j;
    generate
        for (j = 0; j < N; j = j + 1) begin : split
            assign a_skew_in[j] = bram_a_rd_data[j*8 +: 8];
            assign b_skew_in[j] = bram_b_rd_data[j*8 +: 8];
        end
    endgenerate

    // ── Skew buffers ──────────────────────────
    skew_buffer #(
        .N          (N),
        .DATA_WIDTH (DATA_WIDTH)
    ) skew_a_inst (
        .clk      (clk),
        .rst      (rst_array),  // ✅ rst_array!
        .data_in  (a_skew_in),
        .data_out (a_skewed)
    );

    skew_buffer #(
        .N          (N),
        .DATA_WIDTH (DATA_WIDTH)
    ) skew_b_inst (
        .clk      (clk),
        .rst      (rst_array),  // ✅ rst_array!
        .data_in  (b_skew_in),
        .data_out (b_skewed)
    );

    // ── Systolic array ────────────────────────
    systolic_array #(
        .N          (N),
        .DATA_WIDTH (DATA_WIDTH)
    ) sa_inst (
        .clk   (clk),
        .rst   (rst_array),
        .a_in  (a_skewed),
        .b_in  (b_skewed),
        .c_out (c_out)
    );

    // ── Controller ────────────────────────────
    controller #(
        .N          (N),
        .NUM_TILES  (NUM_TILES),
        .NUM_CHUNKS (NUM_CHUNKS)
    ) ctrl_inst (
        .clk            (clk),
        .rst            (rst),
        .data_in        (s_axis_tdata),
        .data_valid     (s_axis_tvalid),
        .data_last      (s_axis_tlast),
        .data_ready     (s_axis_tready),
        .data_out       (m_axis_tdata),
        .data_out_valid (m_axis_tvalid),
        .data_out_last  (m_axis_tlast),
        .bram_a_wr_en   (bram_a_wr_en),
        .bram_a_wr_addr (bram_a_wr_addr),
        .bram_a_wr_data (bram_a_wr_data),
        .bram_a_rd_addr (bram_a_rd_addr),
        .bram_b_wr_en   (bram_b_wr_en),
        .bram_b_wr_addr (bram_b_wr_addr),
        .bram_b_wr_data (bram_b_wr_data),
        .bram_b_rd_addr (bram_b_rd_addr),
        .bram_c_wr_en   (bram_c_wr_en),
        .bram_c_wr_addr (bram_c_wr_addr),
        .bram_c_rd_addr (bram_c_rd_addr),
        .bram_c_rd_data (bram_c_rd_data),
        .rst_array      (rst_array),
        .done           ()
    );

endmodule  // ✅