module controller #(
    parameter N           = 8,
    parameter TILE_CYCLES = 18,   // ✅ +1 settle
    parameter NUM_TILES   = 96,
    parameter NUM_CHUNKS  = 96
)(
    input  clk, rst,

    input  [63:0] data_in,
    input         data_valid,
    input         data_last,
    output reg    data_ready,

    output reg [63:0] data_out,
    output reg        data_out_valid,
    output reg        data_out_last,

    // BRAM_A
    output reg [6:0]  bram_a_wr_addr,
    output reg [63:0] bram_a_wr_data,
    output reg        bram_a_wr_en,
    output reg [6:0]  bram_a_rd_addr,

    // BRAM_B
    output reg [2:0]  bram_b_wr_addr,
    output reg [63:0] bram_b_wr_data,
    output reg        bram_b_wr_en,
    output reg [2:0]  bram_b_rd_addr,

    // BRAM_C
    output reg [6:0]  bram_c_wr_addr,
    output reg        bram_c_wr_en,
    output reg [6:0]  bram_c_rd_addr,
    input      [23:0] bram_c_rd_data [0:7],  // ✅ thêm input!

    output reg        rst_array,
    output reg        done
);

    localparam IDLE   = 3'd0;
    localparam LOAD_A = 3'd1;
    localparam LOAD_B = 3'd2;
    localparam COMPUTE= 3'd3;
    localparam SAVE   = 3'd4;
    localparam SEND_C = 3'd5;
    localparam DONE_S = 3'd6;

    reg [2:0] state;
    reg [6:0] load_count;
    reg [4:0] cycle_count;  // 0..17
    reg [6:0] tile_count;
    reg [6:0] chunk_count;
    reg [1:0] send_count;   // ✅ thêm mới!

    always @(posedge clk) begin
        if (rst) begin          // ✅ rst không phải rst_in!
            state         <= IDLE;
            cycle_count   <= 0;
            tile_count    <= 0;
            chunk_count   <= 0;
            load_count    <= 0;
            send_count    <= 0;
            rst_array     <= 1;
            done          <= 0;
            data_ready    <= 0;
            data_out_valid<= 0;
            bram_a_wr_en  <= 0;
            bram_b_wr_en  <= 0;
            bram_c_wr_en  <= 0;
        end else begin
            case (state)

                IDLE: begin
                    rst_array <= 1;
                    state     <= LOAD_A;
                end

                LOAD_A: begin
                    data_ready <= 1;
                    if (data_valid) begin
                        bram_a_wr_en   <= 1;
                        bram_a_wr_addr <= load_count;
                        bram_a_wr_data <= data_in;
                        load_count     <= load_count + 1;
                    end else begin
                        bram_a_wr_en <= 0;
                    end
                    if (data_last & data_valid) begin
                        state        <= LOAD_B;
                        load_count   <= 0;
                        data_ready   <= 0;
                        bram_a_wr_en <= 0;
                    end
                end

                LOAD_B: begin
                    data_ready <= 1;
                    if (data_valid) begin
                        bram_b_wr_en   <= 1;
                        bram_b_wr_addr <= load_count[2:0];
                        bram_b_wr_data <= data_in;
                        load_count     <= load_count + 1;
                    end else begin
                        bram_b_wr_en <= 0;
                    end
                    if (data_last & data_valid) begin
                        state        <= COMPUTE;
                        load_count   <= 0;
                        data_ready   <= 0;
                        bram_b_wr_en <= 0;
                        rst_array    <= 1;
                    end
                end

                COMPUTE: begin
                    rst_array   <= 0;  // ✅ clear rst ngay!
                    cycle_count <= cycle_count + 1;

                    if (cycle_count < N)
                        bram_b_rd_addr <= cycle_count[2:0];

                    bram_a_rd_addr <= tile_count;

                    if (cycle_count == TILE_CYCLES - 1) begin
                        cycle_count <= 0;
                        if (tile_count == NUM_TILES - 1) begin
                            tile_count <= 0;
                            state      <= SAVE;
                        end else begin
                            tile_count <= tile_count + 1;
                            state      <= LOAD_B;
                        end
                    end
                end

                SAVE: begin
                    bram_c_wr_en   <= 1;
                    bram_c_wr_addr <= chunk_count;
                    if (chunk_count == NUM_CHUNKS - 1) begin
                        bram_c_wr_en <= 0;
                        state        <= SEND_C;
                    end else begin
                        chunk_count <= chunk_count + 1;
                        rst_array   <= 1;
                        state       <= LOAD_B;
                    end
                end

                SEND_C: begin
                    if (send_count == 2'd0) begin
                        bram_c_rd_addr <= load_count;
                        data_out_valid <= 0;
                    end else begin
                        data_out_valid <= 1;
                        case (send_count)
                            2'd1: data_out <= {8'd0, bram_c_rd_data[1],
                                               8'd0, bram_c_rd_data[0]};
                            2'd2: data_out <= {8'd0, bram_c_rd_data[3],
                                               8'd0, bram_c_rd_data[2]};
                            2'd3: data_out <= {8'd0, bram_c_rd_data[5],
                                               8'd0, bram_c_rd_data[4]};
                            2'd0: data_out <= {8'd0, bram_c_rd_data[7],
                                               8'd0, bram_c_rd_data[6]};
                        endcase
                        data_out_last <= (load_count == NUM_CHUNKS-1)
                                      && (send_count == 2'd3);
                    end

                    send_count <= send_count + 1;

                    if (send_count == 2'd3)
                        load_count <= load_count + 1;

                    if (load_count == NUM_CHUNKS && send_count == 2'd0) begin
                        state          <= DONE_S;
                        data_out_valid <= 0;
                    end
                end

                DONE_S: begin
                    done <= 1;
                end

            endcase
        end
    end
endmodule