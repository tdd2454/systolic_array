module axil_regs (
    input  wire        clk,
    input  wire        rst_n,

    input  wire [3:0]  awaddr,
    input  wire        awvalid,
    output wire        awready,

    input  wire [31:0] wdata,
    input  wire        wvalid,
    output wire        wready,

    output reg  [1:0]  bresp,
    output reg         bvalid,
    input  wire        bready,

    input  wire [3:0]  araddr,
    input  wire        arvalid,
    output wire        arready,

    output reg  [31:0] rdata,
    output wire [1:0]  rresp,
    output reg         rvalid,
    input  wire        rready,

    output reg         start_out,
    input  wire        done_in,
    output reg  [31:0] base_addr_a,
    output reg  [31:0] base_addr_b
);

    // ── Slave luôn sẵn sàng nhận AW và W ──────────────────
    // Không tạo dependency giữa awready và wvalid → tránh deadlock
    assign awready = 1'b1;
    assign wready  = 1'b1;
    assign arready = !rvalid;   // không nhận AR mới khi đang xử lý read
    assign rresp   = 2'b00;

    // ── AW/W channel có thể đến so le → dùng flag lưu lại ─
    reg        aw_recv;
    reg [3:0]  aw_addr_r;
    reg        w_recv;
    reg [31:0] w_data_r;

    // Transaction thực sự khi cả hai channel đã có
    wire write_fire = (aw_recv || awvalid) && (w_recv || wvalid);

    // Địa chỉ và data hiệu quả tại thời điểm fire
    wire [3:0]  eff_addr = aw_recv ? aw_addr_r : awaddr;
    wire [31:0] eff_data = w_recv  ? w_data_r  : wdata;

    // ── Write logic ────────────────────────────────────────
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            aw_recv     <= 0;
            w_recv      <= 0;
            aw_addr_r   <= 0;
            w_data_r    <= 0;
            start_out   <= 0;
            base_addr_a <= 0;
            base_addr_b <= 0;
            bvalid      <= 0;
            bresp       <= 0;
        end else begin
            start_out <= 0;  // default: pulse 1 cycle

            // Lưu AW nếu W chưa đến
            if (awvalid && !w_recv && !write_fire) begin
                aw_recv   <= 1;
                aw_addr_r <= awaddr;
            end

            // Lưu W nếu AW chưa đến
            if (wvalid && !aw_recv && !write_fire) begin
                w_recv   <= 1;
                w_data_r <= wdata;
            end

            // Fire: cả hai channel đã có
            if (write_fire) begin
                aw_recv <= 0;
                w_recv  <= 0;
                case (eff_addr)
                    4'h0: start_out   <= eff_data[0];
                    4'h4: base_addr_a <= eff_data;
                    4'h8: base_addr_b <= eff_data;
                endcase
                bvalid <= 1;
                bresp  <= 2'b00;
            end

            // Xóa bvalid sau khi ARM nhận response
            // Ưu tiên write_fire nếu xảy ra cùng lúc
            if (bvalid && bready && !write_fire)
                bvalid <= 0;
        end
    end

    // ── Read logic ─────────────────────────────────────────
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rvalid <= 0;
            rdata  <= 0;
        end else begin
            if (arvalid && arready) begin
                rvalid <= 1;
                case (araddr)
                    4'h0: rdata <= {31'b0, done_in};
                    4'h4: rdata <= base_addr_a;     // ARM verify được
                    4'h8: rdata <= base_addr_b;     // ARM verify được
                    default: rdata <= 32'hDEADBEEF; // debug: địa chỉ lạ
                endcase
            end
            if (rvalid && rready)
                rvalid <= 0;
        end
    end

endmodule