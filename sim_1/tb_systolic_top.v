`timescale 1ns/1ps

module tb_systolic_top;

    // ── Parameters ────────────────────────────
    parameter CLK_PERIOD = 10;  // 100MHz

    // ── DUT signals ───────────────────────────
    reg         clk, rst;
    reg  [63:0] s_axis_tdata;
    reg         s_axis_tvalid;
    reg         s_axis_tlast;
    wire        s_axis_tready;
    wire [63:0] m_axis_tdata;
    wire        m_axis_tvalid;
    wire        m_axis_tlast;
    reg         m_axis_tready;

    // ── DUT instantiation ─────────────────────
    systolic_top #(
        .N          (8),
        .DATA_WIDTH (8),
        .ACC_WIDTH  (24),
        .NUM_TILES  (96),
        .NUM_CHUNKS (96)
    ) dut (
        .clk            (clk),
        .rst            (rst),
        .s_axis_tdata   (s_axis_tdata),
        .s_axis_tvalid  (s_axis_tvalid),
        .s_axis_tlast   (s_axis_tlast),
        .s_axis_tready  (s_axis_tready),
        .m_axis_tdata   (m_axis_tdata),
        .m_axis_tvalid  (m_axis_tvalid),
        .m_axis_tlast   (m_axis_tlast),
        .m_axis_tready  (m_axis_tready)
    );

    // ── Clock generation ──────────────────────
    initial clk = 0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // ── Tasks ─────────────────────────────────

    // Task 1: send 1 AXI transfer
    task axi_send;
        input [63:0] data;
        input        last;
        begin
            @(posedge clk);
            s_axis_tdata  <= data;
            s_axis_tvalid <= 1;
            s_axis_tlast  <= last;
            // wait for handshake
            wait(s_axis_tready);
            @(posedge clk);
            s_axis_tvalid <= 0;
            s_axis_tlast  <= 0;
        end
    endtask

    // Task 2: send matrix A
    task send_matrix_A;
        integer k;
        reg [63:0] pack;
        begin
            // A = 96 rows × 64 bits
            // Dùng đơn giản: A[tile] = {1,2,3,4,5,6,7,8}
            for (k = 0; k < 96; k = k + 1) begin
                pack = {8'd8, 8'd7, 8'd6, 8'd5,
                        8'd4, 8'd3, 8'd2, 8'd1};
                axi_send(pack, k == 95);  // last=1 khi k=95
            end
        end
    endtask

    // Task 3: send 1 B tile (8 rows × 64 bits)
    task send_B_tile;
        input [7:0] tile_val;  // simple: fill with same value
        integer row;
        reg [63:0] pack;
        begin
            for (row = 0; row < 8; row = row + 1) begin
                pack = {tile_val, tile_val, tile_val, tile_val,
                        tile_val, tile_val, tile_val, tile_val};
                axi_send(pack, row == 7);  // last=1 khi row=7
            end
        end
    endtask

    // ── Main test ─────────────────────────────
    integer transfer_count;
    reg [63:0] received [0:383];  // 384 transfers

    initial begin
        // Init signals
        rst           = 1;
        s_axis_tvalid = 0;
        s_axis_tlast  = 0;
        s_axis_tdata  = 0;
        m_axis_tready = 1;  // PS luôn sẵn sàng nhận

        // Reset
        repeat(5) @(posedge clk);
        rst = 0;
        repeat(2) @(posedge clk);

        $display("=== START TEST ===");

        // Step 1: Send A
        $display("Sending matrix A...");
        send_matrix_A();
        $display("Matrix A sent!");

        // Step 2: Send B tiles (96 tiles)
        $display("Sending B tiles...");
        // TODO: send 96 B tiles

        // Step 3: Wait for output
        $display("Waiting for result...");
        transfer_count = 0;
        while (!m_axis_tlast) begin
            @(posedge clk);
            if (m_axis_tvalid & m_axis_tready) begin
                received[transfer_count] = m_axis_tdata;
                transfer_count = transfer_count + 1;
            end
        end

        // Step 4: Verify
        $display("=== RESULTS ===");
        // TODO: check expected values

        $display("=== TEST DONE ===");
        $finish;
    end

endmodule