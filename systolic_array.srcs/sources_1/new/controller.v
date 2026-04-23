module controller #(
  parameter N = 8,
  parameter K = 768,
  parameter N_mat = 768,
  parameter M = 1 // seq_len=1 cho ??n gi?n
)(
  input wire clk, rst_n, start, done_ack,
  input wire [N*N*ACC_WIDTH-1:0] acc_out, // t? systolic array
  output reg en, clear, done,
  output reg [ADDR_W-1:0] addr_a, addr_b, addr_c,
  output reg wr_en_c,
  output reg [ACC_WIDTH-1:0] wr_data_c
);

localparam IDLE = 3'd0;
localparam LOAD = 3'd1;
localparam RUN = 3'd2;
localparam DRAIN = 3'd3;
localparam ACCUM = 3'd4;
localparam DONE = 3'd5;

reg [2:0] state, next_state;
reg [$clog2(N)-1:0] run_cnt;
reg [$clog2(2*N)-1:0] drain_cnt;
reg [$clog2(K/N)-1:0] tk;
reg [$clog2(N_mat/N)-1:0] tn, tm;

// Sequential: state register + counters
always @(posedge clk or negedge rst_n) begin
  if (!rst_n) begin
    state <= "000";
    run_cnt <= 0; drain_cnt <= 0;
    tk <= 0; tn <= 0; tm <= 0;
  end else begin
    state <= next_state;
    // counter logic m?i state
    case (state)
      RUN: run_cnt <= (run_cnt == N-1) ? 0 : run_cnt + 1;
      DRAIN: drain_cnt <= (drain_cnt == (2*N) - 2) ? 0 : drain_cnt + 1;
      ACCUM: begin
        if (tk == K/N-1) begin // vòng tk xong
          tk <= 0;
          if (tn == N_mat/N-1) begin // vòng tn xong
            tn <= 0; tm <= tm + 1;
          end else tn <= tn + 1;
        end else tk <= tk + 1;
      end
    endcase
  end
end

// Combinational: next state logic
always @(*) begin
  next_state = state;
  case (state)
    IDLE: if (start) next_state = LOAD;
    LOAD: next_state = RUN;
    RUN: if (run_cnt == N-1) next_state = DRAIN;
    DRAIN: if (drain_cnt == 2*N-2) next_state = ACCUM;
    ACCUM: if (tm == M/N-1 && tn N_mat/N-1 ??? && tk == K/N-1)
             next_state = DONE;
         else next_state = ACCUM;
    DONE: if (done_ack) next_state = IDLE;
  endcase
end

// Output logic
assign en = (state == RUN) || (state == LOAD);
assign clear = (state == ???);
assign done = (state == ???);
assign addr_a = tm * (K/N) * N + tk * N + run_cnt; // ví d?