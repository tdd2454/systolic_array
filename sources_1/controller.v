// =============================================================================
// controller.v — Tiled Matrix-Multiply FSM Controller
// =============================================================================
// PURPOSE:
//   Drives the systolic array to compute C = A × B for large matrices
//   (K × N_MAT default: 768 × 768) by breaking the work into N×N tiles and
//   accumulating partial sums into BRAM C.
//
// TILING STRATEGY:
//   Full multiply C[N_MAT×N_MAT] = A[N_MAT×K] × B[K×N_MAT]
//   Split into (K/N) × (N_MAT/N) tiles, each requiring N cycles of array work.
//     K_TILES  = K     / N  (number of k-dimension tiles, default 96)
//     N_TILES  = N_MAT / N  (number of output column tiles, default 96)
//   Total tiles = K_TILES × N_TILES = 9216
//
// FSM STATE MACHINE:
//
//   IDLE ──(start)──► LOAD ──► RUN ──(run_cnt==N-1)──► DRAIN
//    ▲                                                      │
//    │                                         (drain_cnt==2N-2)
//    │                                                      ▼
//    └──────────(all tiles done)────────── DONE ◄── ACCUM ◄─┘
//
//   IDLE  : wait for start pulse
//   LOAD  : assert clear=1 for one cycle — resets all PE accumulators
//           also asserts en=1 (first data row loaded into shift chain)
//   RUN   : en=1, clear=0 — N cycles feeding one column of A and one row of B
//           into the skew buffer + array (run_cnt counts 0..N-1)
//   DRAIN : en=0 — wait 2N-2 cycles for the last values to ripple through
//           the N-deep pipeline and reach PE[N-1][N-1]
//   ACCUM : write all N×N acc values from acc_out into BRAM C (adds to existing
//           partial sum if tk > 0).  Advances tile counters (tk, tn).
//           rd_addr_c leads wr_addr_c by 1 cycle to absorb BRAM read latency.
//           If more tiles remain → LOAD; else → DONE.
//   DONE  : assert done=1, wait for done_ack.
//
// BRAM C READ-MODIFY-WRITE TIMING:
//   cycle 0 (ACCUM): rd_addr_c = tn*N*N + acc_wr_cnt[0]   (read issued)
//   cycle 1 (ACCUM): rd_data_c valid; acc_wr_cnt_d = 0
//                    wr_addr_c = tn*N*N + 0
//                    wr_data_c = acc_out[0] + rd_data_c    (write)
//   → wr_en_c uses state_d (1-cycle delayed) so first write happens cycle 1.
//
// PARAMETERS:
//   N     = 8    (systolic array size)
//   K     = 768  (inner dimension of A)
//   N_MAT = 768  (width of B / columns of C)
//   DW    = 8    (data width, unused here but passed through)
//   AW    = 32   (accumulator / BRAM C word width)
// =============================================================================

module controller #(
    parameter N     = 8,
    parameter K     = 768,
    parameter N_MAT = 768,
    parameter DW    = 8,
    parameter AW    = 32
)(
    input  wire clk,
    input  wire rst_n,

    input  wire start,
    input  wire done_ack,
    output wire done,
    output wire done_tile,

    output wire en,
    output wire [$clog2(K/N)-1:0]   rd_addr_a,
    output wire [$clog2(K)-1:0]       rd_addr_b,
    output wire clear,

    // BRAM C — read-modify-write for partial sum accumulation
    // rd_addr_c leads wr_addr_c by 1 cycle (BRAM read latency compensation)
    output wire [$clog2(N_MAT)-1:0] rd_addr_c,  // 13 bit for N_MAT=768,N=8
    output wire [$clog2(N_MAT)-1:0] wr_addr_c,
    output wire                         wr_en_c,
    output wire [AW-1:0]                wr_data_c,
    input  wire [AW-1:0]                rd_data_c,

    // Packed accumulator outputs from systolic array: N*N words of AW bits
    input  wire [N*N*AW-1:0]           acc_out
);

    // ── Tile counts ────────────────────────────────────────────────────────
    localparam K_TILES = K     / N;   // 96
    localparam N_TILES = N_MAT / N;   // 96

    // ── State encoding ─────────────────────────────────────────────────────
    localparam IDLE  = 3'd0;
    localparam LOAD  = 3'd1;
    localparam RUN   = 3'd2;
    localparam DRAIN = 3'd3;
    localparam ACCUM = 3'd4;
    localparam DONE  = 3'd5;

    // ── Registers ──────────────────────────────────────────────────────────
    reg [2:0]                  state, next_state;
    reg [$clog2(N)-1:0]        run_cnt;     // 0..N-1    (3 bit for N=8)
    reg [$clog2(2*N)-1:0]      drain_cnt;   // 0..2N-2   (4 bit for N=8)
    reg [$clog2(K_TILES)-1:0]  tk;          // 0..95     (7 bit)
    reg [$clog2(N_TILES)-1:0]  tn;          // 0..95     (7 bit)
    reg [$clog2(N*N)-1:0]      acc_wr_cnt;  // 0..63     (6 bit for N=8)

    // 1-cycle delayed versions for BRAM C read-modify-write timing
    reg [$clog2(N*N)-1:0]      acc_wr_cnt_d;
    reg [2:0]                  state_d;
    reg [$clog2(N_TILES)-1:0]  tn_d;

    // ── Sequential: state + counters + delay regs ──────────────────────────
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state        <= IDLE;
            run_cnt      <= 0;
            drain_cnt    <= 0;
            tk           <= 0;
            tn           <= 0;
            acc_wr_cnt   <= 0;
            acc_wr_cnt_d <= 0;
            state_d      <= IDLE;
            tn_d         <= 0;
        end else begin
            // Advance FSM
            state   <= next_state;
            state_d <= state;

            // Delayed signals for BRAM C write (absorb 1-cycle BRAM latency)
            acc_wr_cnt_d <= acc_wr_cnt;
            tn_d         <= tn;

            // Counter updates
            case (state)
                RUN: begin
                    run_cnt <= (run_cnt == N-1) ? 0 : run_cnt + 1;
                end

                DRAIN: begin
                    drain_cnt <= (drain_cnt == 2*N-2) ? 0 : drain_cnt + 1;
                end

                ACCUM: begin
                    if (acc_wr_cnt == N*N-1) begin
                        acc_wr_cnt <= 0;
                        if (tk == K_TILES-1) begin
                            tk <= 0;
                            tn <= (tn == N_TILES-1) ? 0 : tn + 1;
                        end else begin
                            tk <= tk + 1;
                        end
                    end else begin
                        acc_wr_cnt <= acc_wr_cnt + 1;
                    end
                end
            endcase
        end
    end

    // ── Combinational: next-state logic ────────────────────────────────────
    always @(*) begin
        next_state = state;
        case (state)
            IDLE:  if (start)               next_state = LOAD;
            LOAD:                           next_state = RUN;
            RUN:   if (run_cnt  == N-1)     next_state = DRAIN;
            DRAIN: if (drain_cnt == 2*N-2)  next_state = ACCUM;
            ACCUM: begin
                if (acc_wr_cnt == N*N-1 && tk == K_TILES-1 && tn == N_TILES-1)
                    next_state = DONE;
                else
                    next_state = LOAD;
            end
            DONE:  if (done_ack)            next_state = IDLE;
            default: next_state = IDLE;
        endcase
    end

    // ── Output assignments ─────────────────────────────────────────────────

    // Systolic array control
    assign done  = (state == DONE);
    assign en    = (state == RUN) || (state == LOAD);
    assign clear = (state == LOAD);

    // BRAM C: rd_addr issues 1 cycle ahead of wr_addr to absorb read latency
    assign rd_addr_c = tn   * N + acc_wr_cnt[$clog2(N)-1:0]; // col j = acc_wr_cnt % N    // current cycle: issue read
    assign wr_addr_c = tn_d * N + acc_wr_cnt_d[$clog2(N)-1:0];  // next cycle:   write back
    assign wr_en_c   = (state_d == ACCUM);              // write 1 cycle after read
    assign wr_data_c = acc_out[acc_wr_cnt_d * AW +: AW] + rd_data_c;

endmodule