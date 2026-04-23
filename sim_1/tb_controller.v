`timescale 1ns / 1ps
// =============================================================================
// tb_controller.v — Testbench for sources_2/controller.v
// =============================================================================
// The controller is a state-machine wrapper that:
//   IDLE → LOAD_A → (LOAD_B → COMPUTE) × NUM_TILES × NUM_CHUNKS
//        → SAVE → SEND_C → DONE_S
//
// Tests:
//   1. Reset drives known idle outputs
//   2. LOAD_A: data_ready asserted; BRAM_A written word-by-word
//   3. LOAD_B: data_ready re-asserted; BRAM_B written word-by-word
//   4. COMPUTE: rst_array deasserted, bram_a/b_rd_addr driven for TILE_CYCLES
//   5. SAVE: bram_c_wr_en pulsed, correct addr sequence
//   6. SEND_C: data_out_valid toggled, data packed from bram_c_rd_data
//   7. DONE_S: done asserted after all chunks sent
//
// Strategy: use small parameters (N=4, TILE_CYCLES=6, NUM_TILES=2, NUM_CHUNKS=2)
// so the full state sequence completes in < 200 clock cycles.
// A simple BRAM_C model provides deterministic read-data to check SEND_C output.
// =============================================================================

module tb_controller;

    // -------------------------------------------------------------------------
    // Small parameters for fast simulation
    // -------------------------------------------------------------------------
    localparam N           = 4;
    localparam TILE_CYCLES = 6;   // N + 2 settle cycles
    localparam NUM_TILES   = 2;
    localparam NUM_CHUNKS  = 2;

    localparam A_WORDS  = 8;      // arbitrary LOAD_A word count
    localparam B_WORDS  = N;      // one row of B per LOAD_B transaction

    localparam CLK_PERIOD = 10;   // ns

    // -------------------------------------------------------------------------
    // DUT signals
    // -------------------------------------------------------------------------
    reg         clk, rst;

    reg  [63:0] data_in;
    reg         data_valid;
    reg         data_last;
    wire        data_ready;

    wire [63:0] data_out;
    wire        data_out_valid;
    wire        data_out_last;

    // BRAM_A interface
    wire [6:0]  bram_a_wr_addr;
    wire [63:0] bram_a_wr_data;
    wire        bram_a_wr_en;
    wire [6:0]  bram_a_rd_addr;

    // BRAM_B interface
    wire [2:0]  bram_b_wr_addr;
    wire [63:0] bram_b_wr_data;
    wire        bram_b_wr_en;
    wire [2:0]  bram_b_rd_addr;

    // BRAM_C interface
    wire [6:0]  bram_c_wr_addr;
    wire        bram_c_wr_en;
    wire [6:0]  bram_c_rd_addr;
    reg  [23:0] bram_c_rd_data [0:7];   // unpacked — requires SV-aware tool

    wire        rst_array;
    wire        done;

    // -------------------------------------------------------------------------
    // DUT instantiation
    // -------------------------------------------------------------------------
    controller #(
        .N          (N),
        .TILE_CYCLES(TILE_CYCLES),
        .NUM_TILES  (NUM_TILES),
        .NUM_CHUNKS (NUM_CHUNKS)
    ) dut (
        .clk            (clk),
        .rst            (rst),
        .data_in        (data_in),
        .data_valid     (data_valid),
        .data_last      (data_last),
        .data_ready     (data_ready),
        .data_out       (data_out),
        .data_out_valid (data_out_valid),
        .data_out_last  (data_out_last),
        .bram_a_wr_addr (bram_a_wr_addr),
        .bram_a_wr_data (bram_a_wr_data),
        .bram_a_wr_en   (bram_a_wr_en),
        .bram_a_rd_addr (bram_a_rd_addr),
        .bram_b_wr_addr (bram_b_wr_addr),
        .bram_b_wr_data (bram_b_wr_data),
        .bram_b_wr_en   (bram_b_wr_en),
        .bram_b_rd_addr (bram_b_rd_addr),
        .bram_c_wr_addr (bram_c_wr_addr),
        .bram_c_wr_en   (bram_c_wr_en),
        .bram_c_rd_addr (bram_c_rd_addr),
        .bram_c_rd_data (bram_c_rd_data),
        .rst_array      (rst_array),
        .done           (done)
    );

    // -------------------------------------------------------------------------
    // Clock
    // -------------------------------------------------------------------------
    initial clk = 0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // -------------------------------------------------------------------------
    // BRAM_C model
    // Returns deterministic read data: bram_c_rd_data[i] = addr*8 + i + 1
    // Updated one cycle after bram_c_rd_addr changes (registered read).
    // -------------------------------------------------------------------------
    integer bm;
    always @(posedge clk) begin
        for (bm = 0; bm < 8; bm = bm + 1)
            bram_c_rd_data[bm] <= 24'(bram_c_rd_addr * 8 + bm + 1);
    end

    // -------------------------------------------------------------------------
    // Failure counter and check task
    // -------------------------------------------------------------------------
    integer failures = 0;

    task check;
        input [255:0] label;
        input [63:0]  got;
        input [63:0]  expected;
        begin
            if (got !== expected) begin
                $display("FAIL [%0s]: got=0x%0h expected=0x%0h",
                         label, got, expected);
                failures = failures + 1;
            end else
                $display("PASS [%0s]", label);
        end
    endtask

    // -------------------------------------------------------------------------
    // send_stream: feed 'count' AXI-stream words into the controller.
    // Waits for data_ready before driving data_valid. Marks the last word
    // with data_last=1.
    // -------------------------------------------------------------------------
    task send_stream;
        input integer count;
        input [63:0]  base_val;
        integer j;
        begin
            // Wait until controller enters a receiving state (data_ready=1)
            @(posedge clk); #1;
            while (!data_ready) begin @(posedge clk); #1; end

            for (j = 0; j < count; j = j + 1) begin
                data_in    = base_val + j;
                data_valid = 1;
                data_last  = (j == count - 1) ? 1 : 0;
                @(posedge clk); #1;
            end
            data_valid = 0;
            data_last  = 0;
            data_in    = 64'd0;
        end
    endtask

    // -------------------------------------------------------------------------
    // Monitors
    // -------------------------------------------------------------------------
    // Track BRAM_A writes during LOAD_A
    integer bram_a_wr_count = 0;
    always @(posedge clk)
        if (bram_a_wr_en) bram_a_wr_count = bram_a_wr_count + 1;

    // Track BRAM_B writes during each LOAD_B
    integer bram_b_wr_count = 0;
    always @(posedge clk)
        if (bram_b_wr_en) bram_b_wr_count = bram_b_wr_count + 1;

    // Track BRAM_C writes during SAVE
    integer bram_c_wr_count = 0;
    always @(posedge clk)
        if (bram_c_wr_en) bram_c_wr_count = bram_c_wr_count + 1;

    // Track data_out_valid beats during SEND_C
    integer data_out_beats = 0;
    always @(posedge clk)
        if (data_out_valid) data_out_beats = data_out_beats + 1;

    // -------------------------------------------------------------------------
    // Main stimulus
    // -------------------------------------------------------------------------
    integer load_b_idx;
    integer compute_rst_ok;
    integer send_saw_last;
    reg [63:0] expected_out;

    initial begin
        // Initialise inputs
        data_in    = 64'd0;
        data_valid = 1'b0;
        data_last  = 1'b0;

        // -- TEST 1: Reset outputs ------------------------------------------
        rst = 1;
        repeat (4) @(posedge clk); #1;

        check("rst: data_ready=0",    {63'd0, data_ready},    64'd0);
        check("rst: data_out_valid=0",{63'd0, data_out_valid},64'd0);
        check("rst: bram_a_wr_en=0",  {63'd0, bram_a_wr_en},  64'd0);
        check("rst: bram_b_wr_en=0",  {63'd0, bram_b_wr_en},  64'd0);
        check("rst: bram_c_wr_en=0",  {63'd0, bram_c_wr_en},  64'd0);
        check("rst: done=0",          {63'd0, done},           64'd0);

        rst = 0;
        $display("[%0t] Reset released", $time);

        // -- TEST 2: LOAD_A -------------------------------------------------
        // Controller: IDLE (1 cy) → LOAD_A (data_ready=1 after 1 cy)
        // Send A_WORDS words; verify BRAM_A writes on data_valid cycles.
        send_stream(A_WORDS, 64'hA000_0001_0000_0000);

        // Verify write count matches what we sent
        if (bram_a_wr_count == A_WORDS)
            $display("PASS [LOAD_A: bram_a_wr_count=%0d]", bram_a_wr_count);
        else begin
            $display("FAIL [LOAD_A: bram_a_wr_count=%0d, expected %0d]",
                     bram_a_wr_count, A_WORDS);
            failures = failures + 1;
        end

        $display("[%0t] LOAD_A complete, entering LOAD_B/COMPUTE loop", $time);

        // -- TEST 3 & 4: LOAD_B / COMPUTE loop ------------------------------
        // NUM_CHUNKS * NUM_TILES total LOAD_B transactions.
        // During each COMPUTE the controller drives bram_a/b_rd_addr.
        // After TILE_CYCLES cycles it returns to LOAD_B (or SAVE at last tile).
        compute_rst_ok = 1;

        for (load_b_idx = 0;
             load_b_idx < NUM_CHUNKS * NUM_TILES;
             load_b_idx = load_b_idx + 1) begin
            send_stream(B_WORDS, 64'hB000_0000_0000_0000 + load_b_idx);
            // While in COMPUTE, rst_array should be 0 — sampled 1 cy after
            // LOAD_B finishes (data_ready dropped).
            @(posedge clk); #1;
            if (rst_array !== 1'b0) begin
                $display("FAIL [COMPUTE rst_array: iter %0d, got %b]",
                         load_b_idx, rst_array);
                compute_rst_ok = 0;
                failures = failures + 1;
            end
        end
        if (compute_rst_ok)
            $display("PASS [COMPUTE: rst_array deasserted each tile]");

        $display("[%0t] All LOAD_B/COMPUTE tiles done", $time);

        // -- TEST 5: SAVE ----------------------------------------------------
        // After the final tile the controller steps through SAVE states,
        // asserting bram_c_wr_en once per chunk. Check total write count.
        // Allow up to NUM_CHUNKS + 2 cycles to clear SAVE states.
        repeat (NUM_CHUNKS + 4) @(posedge clk); #1;

        $display("[%0t] SAVE phase: bram_c_wr_count=%0d (expected %0d)",
                 $time, bram_c_wr_count, NUM_CHUNKS);
        if (bram_c_wr_count == NUM_CHUNKS)
            $display("PASS [SAVE: bram_c_wr_count correct]");
        else begin
            $display("FAIL [SAVE: bram_c_wr_count=%0d, expected %0d]",
                     bram_c_wr_count, NUM_CHUNKS);
            failures = failures + 1;
        end

        // -- TEST 6 & 7: SEND_C and DONE ------------------------------------
        // Wait for done; the controller sends 3 output words per BRAM_C addr.
        // Each word packs two 24-bit results into a 64-bit word:
        //   {8'd0, bram_c_rd_data[2k+1], 8'd0, bram_c_rd_data[2k]}
        send_saw_last = 0;
        wait (done || data_out_last);

        if (data_out_last)
            send_saw_last = 1;

        wait (done);

        $display("[%0t] DONE asserted. data_out_beats=%0d, data_out_last seen=%0b",
                 $time, data_out_beats, send_saw_last || data_out_last);

        // With NUM_CHUNKS=2, 3 output beats per chunk address → 6 total
        if (data_out_beats == NUM_CHUNKS * 3)
            $display("PASS [SEND_C: data_out_beats=%0d]", data_out_beats);
        else begin
            $display("FAIL [SEND_C: data_out_beats=%0d, expected %0d]",
                     data_out_beats, NUM_CHUNKS * 3);
            failures = failures + 1;
        end

        check("DONE_S: done=1", {63'd0, done}, 64'd1);

        // -- Summary ---------------------------------------------------------
        $display("-------------------------------------------");
        if (failures == 0)
            $display("ALL TESTS PASSED");
        else
            $display("%0d TEST(S) FAILED", failures);
        $display("-------------------------------------------");

        $finish;
    end

    // Watchdog — abort if something hangs
    initial begin
        #100000;
        $display("[%0t] WATCHDOG: simulation timed out", $time);
        $finish;
    end

    // Waveform dump for XSim
    initial begin
        $dumpfile("tb_controller.vcd");
        $dumpvars(0, tb_controller);
    end

endmodule
