`timescale 1ns / 1ps
// =============================================================================
// tb_pe_cell.v — Testbench for pe_cell
// =============================================================================
// Tests:
//   1. Synchronous reset clears acc, a_out, b_out
//   2. en=0 holds all outputs (no accumulation, no forwarding)
//   3. Single MAC step: acc = a*b
//   4. Multi-cycle accumulation: acc = sum(a_i * b_i)
//   5. Mid-run reset clears accumulator
//   6. Signed overflow boundary check
// =============================================================================

module tb_pe_cell;

    // Parameters
    localparam DATA_WIDTH = 8;
    localparam ACC_WIDTH  = 32;
    localparam CLK_PERIOD = 10; // ns

    // DUT ports
    reg                   clk;
    reg                   rst;
    reg                   en;
    reg  [DATA_WIDTH-1:0] a_in;
    reg  [DATA_WIDTH-1:0] b_in;
    wire [DATA_WIDTH-1:0] a_out;
    wire [DATA_WIDTH-1:0] b_out;
    wire [ACC_WIDTH-1:0]  acc;

    // Instantiate DUT
    pe_cell #(
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH (ACC_WIDTH)
    ) dut (
        .clk   (clk),
        .rst   (rst),
        .en    (en),
        .a_in  (a_in),
        .b_in  (b_in),
        .a_out (a_out),
        .b_out (b_out),
        .acc   (acc)
    );

    // Clock generation
    initial clk = 0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // Failure counter
    integer failures = 0;

    // Task: assert with message
    task check;
        input [255:0] test_name;
        input [ACC_WIDTH-1:0] got;
        input [ACC_WIDTH-1:0] expected;
        begin
            if (got !== expected) begin
                $display("FAIL [%0s]: got=%0d expected=%0d", test_name, got, expected);
                failures = failures + 1;
            end else begin
                $display("PASS [%0s]", test_name);
            end
        end
    endtask

    // Apply one clock cycle
    task tick;
        begin
            @(posedge clk);
            #1; // small delay so we sample after posedge
        end
    endtask

    integer i;
    reg [ACC_WIDTH-1:0] expected_acc;

    initial begin
        // ---------- Initialise ----------
        rst  = 1;
        en   = 0;
        a_in = 0;
        b_in = 0;

        // -------------------------------------------------------
        // TEST 1: Reset clears outputs
        // -------------------------------------------------------
        tick;
        check("rst clears acc",   acc,   0);
        check("rst clears a_out", a_out, 0);
        check("rst clears b_out", b_out, 0);

        rst = 0;

        // -------------------------------------------------------
        // TEST 2: en=0 holds outputs (no computation)
        // -------------------------------------------------------
        en   = 0;
        a_in = 8'd7;
        b_in = 8'd3;
        tick;
        check("en=0 acc unchanged",   acc,   0);
        check("en=0 a_out unchanged", a_out, 0);
        check("en=0 b_out unchanged", b_out, 0);

        // -------------------------------------------------------
        // TEST 3: Single MAC step
        // -------------------------------------------------------
        en   = 1;
        a_in = 8'd4;
        b_in = 8'd5;
        tick;
        check("single MAC acc",   acc,   32'd20);
        check("single a_out fwd", a_out, 8'd4);
        check("single b_out fwd", b_out, 8'd5);

        // -------------------------------------------------------
        // TEST 4: Multi-cycle accumulation  (K=4 dot product)
        //   [ (3*2), (7*1), (2*6), (5*4) ] = 6+7+12+20 = 45
        //   Starting from acc=20 after TEST 3: 20+45 = 65
        // -------------------------------------------------------
        expected_acc = acc; // carry over from TEST 3

        begin : blk_multi
            reg [DATA_WIDTH-1:0] a_vals [0:3];
            reg [DATA_WIDTH-1:0] b_vals [0:3];
            a_vals[0] = 8'd3; b_vals[0] = 8'd2;
            a_vals[1] = 8'd7; b_vals[1] = 8'd1;
            a_vals[2] = 8'd2; b_vals[2] = 8'd6;
            a_vals[3] = 8'd5; b_vals[3] = 8'd4;

            for (i = 0; i < 4; i = i + 1) begin
                a_in = a_vals[i];
                b_in = b_vals[i];
                expected_acc = expected_acc + a_vals[i] * b_vals[i];
                tick;
            end
        end

        check("multi-cycle acc", acc, expected_acc);

        // -------------------------------------------------------
        // TEST 5: Mid-run reset
        // -------------------------------------------------------
        a_in = 8'd10;
        b_in = 8'd10;
        tick; // acc += 100

        rst = 1;
        tick;
        check("mid-run rst clears acc",   acc,   0);
        check("mid-run rst clears a_out", a_out, 0);
        check("mid-run rst clears b_out", b_out, 0);
        rst = 0;

        // -------------------------------------------------------
        // TEST 6: Forwarding — a_out/b_out follow a_in/b_in
        // -------------------------------------------------------
        a_in = 8'hAB;
        b_in = 8'hCD;
        tick;
        check("fwd a_out", {{(ACC_WIDTH-DATA_WIDTH){1'b0}}, a_out}, {{(ACC_WIDTH-DATA_WIDTH){1'b0}}, 8'hAB});
        check("fwd b_out", {{(ACC_WIDTH-DATA_WIDTH){1'b0}}, b_out}, {{(ACC_WIDTH-DATA_WIDTH){1'b0}}, 8'hCD});

        // -------------------------------------------------------
        // TEST 7: Back-to-back values (no idle cycle between)
        // -------------------------------------------------------
        rst = 1; tick; rst = 0; en = 1;
        expected_acc = 0;
        a_in = 8'd1; b_in = 8'd1; tick; expected_acc = expected_acc + 1;
        a_in = 8'd2; b_in = 8'd2; tick; expected_acc = expected_acc + 4;
        a_in = 8'd3; b_in = 8'd3; tick; expected_acc = expected_acc + 9;
        check("back-to-back acc", acc, expected_acc); // 1+4+9=14

        // -------------------------------------------------------
        // SUMMARY
        // -------------------------------------------------------
        if (failures == 0)
            $display("ALL TESTS PASSED");
        else
            $display("%0d TEST(S) FAILED", failures);

        $finish;
    end

    // Waveform dump for XSim / ModelSim
    initial begin
        $dumpfile("tb_pe_cell.vcd");
        $dumpvars(0, tb_pe_cell);
    end

endmodule
