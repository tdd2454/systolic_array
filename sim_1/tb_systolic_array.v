`timescale 1ns / 1ps
// =============================================================================
// tb_systolic_array.v — Testbench for systolic_array
// =============================================================================
// Strategy: drive pre-skewed inputs so that A[i][k] and B[k][j] reach PE[i][j]
// on the same clock edge.  Lane i of a_in carries A[i][k] at input cycle t = k+i;
// lane j of b_in carries B[k][j] at input cycle t = k+j.  Both arrive at PE[i][j]
// at global clock edge T = k+i+j.  After 3(N-1)+1 = 3N-2 enabled clock edges,
// every PE[i][j].acc equals the corresponding element of C = A*B.
//
// Tests:
//   1. Synchronous reset clears all N*N accumulators
//   2. en=0 blocks accumulation even when inputs are presented
//   3. Identity * Identity = Identity
//   4. All-ones * All-ones  -> every C[i][j] = N
//   5. Diagonal scaling: diag(1..N) * I = diag(1..N)
//   6. Arbitrary small integers against a software reference model
//   7. Maximum byte values (255*255*N — no 32-bit overflow for N=4)
// =============================================================================

module tb_systolic_array;

    // -------------------------------------------------------------------------
    // Parameters — use N=4 to keep simulation fast; override as needed
    // -------------------------------------------------------------------------
    localparam N          = 4;
    localparam DATA_WIDTH = 8;
    localparam ACC_WIDTH  = 32;
    localparam CLK_PERIOD = 10; // ns

    // 3(N-1)+1 = 3N-2 enabled clock edges cover the full computation wavefront
    localparam TOTAL_CYCLES = 3*N - 2;

    // -------------------------------------------------------------------------
    // DUT ports
    // -------------------------------------------------------------------------
    reg  clk, rst, en;
    reg  [N*DATA_WIDTH-1:0]  a_in, b_in;
    wire [N*N*ACC_WIDTH-1:0] acc_out;

    systolic_array #(
        .N         (N),
        .DATA_WIDTH(DATA_WIDTH),
        .ACC_WIDTH (ACC_WIDTH)
    ) dut (
        .clk    (clk),
        .rst    (rst),
        .en     (en),
        .a_in   (a_in),
        .b_in   (b_in),
        .acc_out(acc_out)
    );

    // -------------------------------------------------------------------------
    // Clock
    // -------------------------------------------------------------------------
    initial clk = 0;
    always #(CLK_PERIOD/2) clk = ~clk;

    // -------------------------------------------------------------------------
    // Flat row-major test matrices and result arrays
    // -------------------------------------------------------------------------
    reg [DATA_WIDTH-1:0] A     [0:N*N-1]; // A[i][j] = A[i*N+j]
    reg [DATA_WIDTH-1:0] B     [0:N*N-1];
    reg [ACC_WIDTH-1:0]  C_ref [0:N*N-1]; // golden C = A*B
    reg [ACC_WIDTH-1:0]  C_got [0:N*N-1]; // read from acc_out

    integer failures;
    integer i, j;

    // -------------------------------------------------------------------------
    // Task: drive pre-skewed inputs for one input cycle `c`
    //   a_in lane row  = A[row][k] where k = c - row  (zero when out of range)
    //   b_in lane col  = B[k][col] where k = c - col  (zero when out of range)
    // -------------------------------------------------------------------------
    task drive_cycle;
        input integer c;
        integer row, col, k;
        begin
            a_in = 0;
            b_in = 0;
            for (row = 0; row < N; row = row + 1) begin
                k = c - row;
                if (k >= 0 && k < N)
                    a_in[(row+1)*DATA_WIDTH-1 -: DATA_WIDTH] = A[row*N + k];
            end
            for (col = 0; col < N; col = col + 1) begin
                k = c - col;
                if (k >= 0 && k < N)
                    b_in[(col+1)*DATA_WIDTH-1 -: DATA_WIDTH] = B[k*N + col];
            end
        end
    endtask

    // -------------------------------------------------------------------------
    // Task: compute reference C = A * B (software model)
    // -------------------------------------------------------------------------
    task compute_ref;
        integer ii, jj, kk;
        begin
            for (ii = 0; ii < N; ii = ii + 1)
                for (jj = 0; jj < N; jj = jj + 1) begin
                    C_ref[ii*N+jj] = 0;
                    for (kk = 0; kk < N; kk = kk + 1)
                        C_ref[ii*N+jj] = C_ref[ii*N+jj]
                                       + A[ii*N+kk] * B[kk*N+jj];
                end
        end
    endtask

    // -------------------------------------------------------------------------
    // Task: snapshot acc_out into C_got
    // -------------------------------------------------------------------------
    task read_acc;
        integer ii, jj;
        begin
            for (ii = 0; ii < N; ii = ii + 1)
                for (jj = 0; jj < N; jj = jj + 1)
                    C_got[ii*N+jj] =
                        acc_out[(ii*N+jj+1)*ACC_WIDTH-1 -: ACC_WIDTH];
        end
    endtask

    // -------------------------------------------------------------------------
    // Task: reset array, run full matrix multiply, check every PE output
    // -------------------------------------------------------------------------
    task run_and_check;
        input [127:0] label;
        integer c, ii, jj;
        begin
            // Synchronous reset
            rst = 1; en = 0; a_in = 0; b_in = 0;
            @(posedge clk); #1;
            rst = 0; en = 1;

            // Drive TOTAL_CYCLES skewed input vectors
            for (c = 0; c < TOTAL_CYCLES; c = c + 1) begin
                drive_cycle(c);
                @(posedge clk); #1;
            end
            en = 0;

            // Compare DUT output vs software reference
            compute_ref;
            read_acc;
            for (ii = 0; ii < N; ii = ii + 1)
                for (jj = 0; jj < N; jj = jj + 1)
                    if (C_got[ii*N+jj] !== C_ref[ii*N+jj]) begin
                        $display("FAIL [%0s] C[%0d][%0d]: got=%0d exp=%0d",
                                 label, ii, jj,
                                 C_got[ii*N+jj], C_ref[ii*N+jj]);
                        failures = failures + 1;
                    end else
                        $display("PASS [%0s] C[%0d][%0d]=%0d",
                                 label, ii, jj, C_ref[ii*N+jj]);
        end
    endtask

    // -------------------------------------------------------------------------
    // Main stimulus
    // -------------------------------------------------------------------------
    initial begin
        failures = 0;

        // -----------------------------------------------------------------
        // TEST 1: Synchronous reset clears all accumulators
        // -----------------------------------------------------------------
        rst = 1; en = 0; a_in = 0; b_in = 0;
        @(posedge clk); #1;
        begin : chk_reset
            integer ii, jj;
            integer any_fail;
            any_fail = 0;
            for (ii = 0; ii < N; ii = ii + 1)
                for (jj = 0; jj < N; jj = jj + 1)
                    if (acc_out[(ii*N+jj+1)*ACC_WIDTH-1 -: ACC_WIDTH] !== 0) begin
                        $display("FAIL [reset] PE[%0d][%0d] acc != 0", ii, jj);
                        failures = failures + 1;
                        any_fail = 1;
                    end
            if (!any_fail) $display("PASS [reset] all accumulators zero");
        end
        rst = 0;

        // -----------------------------------------------------------------
        // TEST 2: en=0 holds all outputs even when inputs are non-zero
        // -----------------------------------------------------------------
        rst = 1; @(posedge clk); #1; rst = 0;
        en   = 0;
        a_in = {N{8'hFF}};
        b_in = {N{8'hFF}};
        repeat(TOTAL_CYCLES) @(posedge clk);
        #1;
        begin : chk_en0
            integer ii, jj;
            integer any_fail;
            any_fail = 0;
            for (ii = 0; ii < N; ii = ii + 1)
                for (jj = 0; jj < N; jj = jj + 1)
                    if (acc_out[(ii*N+jj+1)*ACC_WIDTH-1 -: ACC_WIDTH] !== 0) begin
                        $display("FAIL [en=0] PE[%0d][%0d] acc=%0d (exp 0)",
                                 ii, jj,
                                 acc_out[(ii*N+jj+1)*ACC_WIDTH-1 -: ACC_WIDTH]);
                        failures = failures + 1;
                        any_fail = 1;
                    end
            if (!any_fail) $display("PASS [en=0] all accumulators held zero");
        end

        // -----------------------------------------------------------------
        // TEST 3: Identity * Identity = Identity
        //   C[i][j] = 1 if i==j, 0 otherwise
        // -----------------------------------------------------------------
        for (i = 0; i < N; i = i + 1)
            for (j = 0; j < N; j = j + 1) begin
                A[i*N+j] = (i == j) ? 8'd1 : 8'd0;
                B[i*N+j] = (i == j) ? 8'd1 : 8'd0;
            end
        run_and_check("I*I");

        // -----------------------------------------------------------------
        // TEST 4: All-ones * All-ones -> every C[i][j] = N
        // -----------------------------------------------------------------
        for (i = 0; i < N*N; i = i + 1) begin A[i] = 8'd1; B[i] = 8'd1; end
        run_and_check("ones*ones");

        // -----------------------------------------------------------------
        // TEST 5: Diagonal scaling  diag(1..N) * I = diag(1..N)
        //   A = diag(1,2,...,N), B = I  ->  C = diag(1,2,...,N)
        // -----------------------------------------------------------------
        for (i = 0; i < N; i = i + 1)
            for (j = 0; j < N; j = j + 1) begin
                A[i*N+j] = (i == j) ? (i + 1) : 8'd0;
                B[i*N+j] = (i == j) ? 8'd1    : 8'd0;
            end
        run_and_check("diag*I");

        // -----------------------------------------------------------------
        // TEST 6: Arbitrary small integers — software reference model check
        //   A[i][j] = i*N+j+1  (1..N^2),  B[i][j] = j+1  (1..N)
        //   Values small enough to guarantee no 32-bit overflow.
        // -----------------------------------------------------------------
        for (i = 0; i < N; i = i + 1)
            for (j = 0; j < N; j = j + 1) begin
                A[i*N+j] = i*N + j + 1;
                B[i*N+j] = j + 1;
            end
        run_and_check("arbitrary");

        // -----------------------------------------------------------------
        // TEST 7: Maximum byte inputs  A=B=0xFF
        //   Each C[i][j] = N * 255 * 255 = 4 * 65025 = 260100 < 2^32 (no overflow)
        // -----------------------------------------------------------------
        for (i = 0; i < N*N; i = i + 1) begin A[i] = 8'hFF; B[i] = 8'hFF; end
        run_and_check("max_values");

        // -----------------------------------------------------------------
        // Summary
        // -----------------------------------------------------------------
        if (failures == 0)
            $display("ALL TESTS PASSED");
        else
            $display("%0d TEST(S) FAILED", failures);

        $finish;
    end

    // Waveform dump for XSim / ModelSim
    initial begin
        $dumpfile("tb_systolic_array.vcd");
        $dumpvars(0, tb_systolic_array);
    end

endmodule
