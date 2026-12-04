// DDR2 throughput under a read-plus-write mix: a drop-in for MIG's memc_tb_top (same ports and parameters), built in
// place of MIG's file. Windows of 2^26 user clocks; every word read is checked. The results appear on the screen through
// ddr_test's readout rows (see the last lines).
module memc_tb_top #(
   parameter C_SIMULATION                  = "FALSE",
   parameter C_NUM_DQ_PINS                 = 4,
   parameter C_MEM_BURST_LEN               = 8,
   parameter C_MEM_NUM_COL_BITS            = 11,
   parameter C_SMALL_DEVICE                = "FALSE",
   parameter C_PORT_ENABLE                 = 6'b111111,
   parameter C_P0_MASK_SIZE                = 4,
   parameter C_P0_DATA_PORT_SIZE           = 32,
   parameter C_P1_MASK_SIZE                = 4,
   parameter C_P1_DATA_PORT_SIZE           = 32,
   parameter C_P0_PORT_MODE                = "BI_MODE",
   parameter C_P1_PORT_MODE                = "BI_MODE",
   parameter C_P2_PORT_MODE                = "RD_MODE",
   parameter C_P3_PORT_MODE                = "RD_MODE",
   parameter C_P4_PORT_MODE                = "RD_MODE",
   parameter C_P5_PORT_MODE                = "RD_MODE",
   parameter C_p0_BEGIN_ADDRESS            = 32'h00000100,
   parameter C_p0_DATA_MODE                = 4'b0010,
   parameter C_p0_END_ADDRESS              = 32'h000002ff,
   parameter C_p0_PRBS_EADDR_MASK_POS      = 32'hfffffc00,
   parameter C_p0_PRBS_SADDR_MASK_POS      = 32'h00000100,
   parameter C_p1_BEGIN_ADDRESS            = 32'h00000300,
   parameter C_p1_DATA_MODE                = 4'b0010,
   parameter C_p1_END_ADDRESS              = 32'h000004ff,
   parameter C_p1_PRBS_EADDR_MASK_POS      = 32'hfffff800,
   parameter C_p1_PRBS_SADDR_MASK_POS      = 32'h00000300,
   parameter C_p2_BEGIN_ADDRESS            = 32'h00000100,
   parameter C_p2_DATA_MODE                = 4'b0010,
   parameter C_p2_END_ADDRESS              = 32'h000002ff,
   parameter C_p2_PRBS_EADDR_MASK_POS      = 32'hfffffc00,
   parameter C_p2_PRBS_SADDR_MASK_POS      = 32'h00000100,
   parameter C_p3_BEGIN_ADDRESS            = 32'h00000100,
   parameter C_p3_DATA_MODE                = 4'b0010,
   parameter C_p3_END_ADDRESS              = 32'h000002ff,
   parameter C_p3_PRBS_EADDR_MASK_POS      = 32'hfffffc00,
   parameter C_p3_PRBS_SADDR_MASK_POS      = 32'h00000100,
   parameter C_p4_BEGIN_ADDRESS            = 32'h00000100,
   parameter C_p4_DATA_MODE                = 4'b0010,
   parameter C_p4_END_ADDRESS              = 32'h000002ff,
   parameter C_p4_PRBS_EADDR_MASK_POS      = 32'hfffffc00,
   parameter C_p4_PRBS_SADDR_MASK_POS      = 32'h00000100,
   parameter C_p5_BEGIN_ADDRESS            = 32'h00000100,
   parameter C_p5_DATA_MODE                = 4'b0010,
   parameter C_p5_END_ADDRESS              = 32'h000002ff,
   parameter C_p5_PRBS_EADDR_MASK_POS      = 32'hfffffc00,
   parameter C_p5_PRBS_SADDR_MASK_POS      = 32'h00000100
  )
  (
   input                    clk0,
   input                    rst0,
   input                    calib_done,
   output		p0_mcb_cmd_en,
   output [2:0]	        p0_mcb_cmd_instr,
   output [5:0]	        p0_mcb_cmd_bl,
   output [29:0]	p0_mcb_cmd_addr,
   input		p0_mcb_cmd_full,
   output		p0_mcb_wr_en,
   output [C_P0_MASK_SIZE - 1:0]	p0_mcb_wr_mask,
   output [C_P0_DATA_PORT_SIZE - 1:0]	p0_mcb_wr_data,
   input		p0_mcb_wr_full,
   input [6:0]	        p0_mcb_wr_fifo_counts,
   output		p0_mcb_rd_en,
   input [C_P0_DATA_PORT_SIZE - 1:0]	p0_mcb_rd_data,
   input		p0_mcb_rd_empty,
   input [6:0]	        p0_mcb_rd_fifo_counts,
   output		p1_mcb_cmd_en,
   output [2:0]	        p1_mcb_cmd_instr,
   output [5:0]	        p1_mcb_cmd_bl,
   output [29:0]	p1_mcb_cmd_addr,
   input		p1_mcb_cmd_full,
   output		p1_mcb_wr_en,
   output [C_P1_MASK_SIZE - 1:0]	p1_mcb_wr_mask,
   output [C_P1_DATA_PORT_SIZE - 1:0]	p1_mcb_wr_data,
   input		p1_mcb_wr_full,
   input [6:0]	        p1_mcb_wr_fifo_counts,
   output		p1_mcb_rd_en,
   input [C_P1_DATA_PORT_SIZE - 1:0]	p1_mcb_rd_data,
   input		p1_mcb_rd_empty,
   input [6:0]	        p1_mcb_rd_fifo_counts,
   output		p2_mcb_cmd_en,
   output [2:0]	        p2_mcb_cmd_instr,
   output [5:0]	        p2_mcb_cmd_bl,
   output [29:0]	p2_mcb_cmd_addr,
   input		p2_mcb_cmd_full,
   output		p2_mcb_wr_en,
   output [3:0]	        p2_mcb_wr_mask,
   output [31:0]	p2_mcb_wr_data,
   input		p2_mcb_wr_full,
   input [6:0]	        p2_mcb_wr_fifo_counts,
   output		p2_mcb_rd_en,
   input [31:0]	        p2_mcb_rd_data,
   input		p2_mcb_rd_empty,
   input [6:0]	        p2_mcb_rd_fifo_counts,
   output		p3_mcb_cmd_en,
   output [2:0]	        p3_mcb_cmd_instr,
   output [5:0]	        p3_mcb_cmd_bl,
   output [29:0]	p3_mcb_cmd_addr,
   input		p3_mcb_cmd_full,
   output		p3_mcb_wr_en,
   output [3:0]	        p3_mcb_wr_mask,
   output [31:0]	p3_mcb_wr_data,
   input		p3_mcb_wr_full,
   input [6:0]	        p3_mcb_wr_fifo_counts,
   output		p3_mcb_rd_en,
   input [31:0]	        p3_mcb_rd_data,
   input		p3_mcb_rd_empty,
   input [6:0]	        p3_mcb_rd_fifo_counts,
   output		p4_mcb_cmd_en,
   output [2:0]	        p4_mcb_cmd_instr,
   output [5:0]	        p4_mcb_cmd_bl,
   output [29:0]	p4_mcb_cmd_addr,
   input		p4_mcb_cmd_full,
   output		p4_mcb_wr_en,
   output [3:0]	        p4_mcb_wr_mask,
   output [31:0]	p4_mcb_wr_data,
   input		p4_mcb_wr_full,
   input [6:0]	        p4_mcb_wr_fifo_counts,
   output		p4_mcb_rd_en,
   input [31:0]	        p4_mcb_rd_data,
   input		p4_mcb_rd_empty,
   input [6:0]	        p4_mcb_rd_fifo_counts,
   output		p5_mcb_cmd_en,
   output [2:0]	        p5_mcb_cmd_instr,
   output [5:0]	        p5_mcb_cmd_bl,
   output [29:0]	p5_mcb_cmd_addr,
   input		p5_mcb_cmd_full,
   output		p5_mcb_wr_en,
   output [3:0]	        p5_mcb_wr_mask,
   output [31:0]	p5_mcb_wr_data,
   input		p5_mcb_wr_full,
   input [6:0]	        p5_mcb_wr_fifo_counts,
   output		p5_mcb_rd_en,
   input [31:0]	        p5_mcb_rd_data,
   input		p5_mcb_rd_empty,
   input [6:0]	        p5_mcb_rd_fifo_counts,
   input                vio_modify_enable,
   input [2:0]          vio_data_mode_value,
   input [2:0]          vio_addr_mode_value,
   output [31:0]        cmp_data,
   output               cmp_data_valid,
   output               cmp_error,
   output               error,
   output [64 + (2*C_P0_DATA_PORT_SIZE - 1):0]     p0_error_status,
   output [64 + (2*C_P1_DATA_PORT_SIZE - 1):0]     p1_error_status,
   output [127 : 0]     p2_error_status,
   output [127 : 0]     p3_error_status,
   output [127 : 0]     p4_error_status,
   output [127 : 0]     p5_error_status
  );

    // --- tie-offs: port 0 only reads, port 1 only writes, the rest are unused
    assign p0_mcb_wr_en = 1'b0;
    assign p0_mcb_wr_mask = 0;
    assign p0_mcb_wr_data = 0;
    assign p1_mcb_rd_en = 1'b0;
    assign p1_mcb_wr_mask = 0;
    assign {p2_mcb_cmd_en, p3_mcb_cmd_en, p4_mcb_cmd_en, p5_mcb_cmd_en} = 4'd0;
    assign {p2_mcb_wr_en, p3_mcb_wr_en, p4_mcb_wr_en, p5_mcb_wr_en} = 4'd0;
    assign {p2_mcb_rd_en, p3_mcb_rd_en, p4_mcb_rd_en, p5_mcb_rd_en} = 4'd0;
    assign {p2_mcb_cmd_instr, p3_mcb_cmd_instr, p4_mcb_cmd_instr, p5_mcb_cmd_instr} = 0;
    assign {p2_mcb_cmd_bl, p3_mcb_cmd_bl, p4_mcb_cmd_bl, p5_mcb_cmd_bl} = 0;
    assign {p2_mcb_cmd_addr, p3_mcb_cmd_addr, p4_mcb_cmd_addr, p5_mcb_cmd_addr} = 0;
    assign {p2_mcb_wr_mask, p3_mcb_wr_mask, p4_mcb_wr_mask, p5_mcb_wr_mask} = 0;
    assign {p2_mcb_wr_data, p3_mcb_wr_data, p4_mcb_wr_data, p5_mcb_wr_data} = 0;
    assign p2_error_status = 0;
    assign p3_error_status = 0;
    assign p4_error_status = 0;
    assign p5_error_status = 0;
    assign cmp_data = 0;
    assign cmp_data_valid = 1'b0;
    assign cmp_error = 1'b0;

    (* ASYNC_REG = "TRUE" *) reg [1:0] cal_s = 2'b00;
    always @(posedge clk0) cal_s <= {cal_s[0], calib_done};
    wire cal = cal_s[1];

    // --- sequencer: fill 4 MB, then windows of 2^26 clocks forever, with a drain between: read, write, both flat out,
    // and reads flat out against a light write stream (one 256-byte burst per 512 clocks), the display's real case
    localparam S_FILL = 3'd0, S_DRAIN = 3'd1, S_RD = 3'd2, S_WR = 3'd3, S_MIX = 3'd4, S_THR = 3'd5;
    reg  [2:0]  st = S_FILL, next_st = S_RD;
    reg  [25:0] t = 26'd0;
    reg  [9:0]  dr = 10'd0;
    reg         run_rd = 1'b0, run_wr = 1'b0;
    wire        wr_beat;
    reg  [18:0] wi = 19'd0;                // writer's word index within 4 MB
    reg  [8:0]  thr = 9'd0;
    reg         thr_req = 1'b0;            // a light-write burst is due; held until it starts, so never dropped
    always @(posedge clk0) begin
        thr <= thr + 9'd1;
        if (st == S_THR && thr == 9'd0) thr_req <= 1'b1;
        else if (wr_beat && wi[4:0] == 5'd0) thr_req <= 1'b0;
    end
    reg  [31:0] n_rd = 0, n_wr = 0, n_ro = 0, n_wo = 0, n_mr = 0, n_mw = 0, n_tr = 0;
    wire        rd_beat, fill_done;

    always @(posedge clk0) begin
        if (rst0 || !cal) begin
            st <= S_FILL; next_st <= S_RD; t <= 0; dr <= 0; run_rd <= 1'b0; run_wr <= 1'b0;
            n_rd <= 0; n_wr <= 0; n_ro <= 0; n_wo <= 0; n_mr <= 0; n_mw <= 0; n_tr <= 0;
        end else begin
            run_rd <= (st == S_RD) || (st == S_MIX) || (st == S_THR);
            run_wr <= (st == S_WR) || (st == S_MIX) || (st == S_FILL);
            if (st == S_FILL) begin
                if (fill_done) begin st <= S_DRAIN; dr <= 0; end
            end else if (st == S_DRAIN) begin
                dr <= dr + 10'd1; n_rd <= 0; n_wr <= 0; t <= 0;
                if (&dr) st <= next_st;
            end else begin
                t <= t + 26'd1;
                if (rd_beat) n_rd <= n_rd + 32'd1;
                if (wr_beat) n_wr <= n_wr + 32'd1;
                if (&t) begin
                    case (st)
                        S_RD:    begin n_ro <= n_rd; next_st <= S_WR; end
                        S_WR:    begin n_wo <= n_wr; next_st <= S_MIX; end
                        S_MIX:   begin n_mr <= n_rd; n_mw <= n_wr; next_st <= S_THR; end
                        default: begin n_tr <= n_rd; next_st <= S_RD; end
                    endcase
                    st <= S_DRAIN; dr <= 0;
                end
            end
        end
    end

    // --- writer (port 1): 32 words of {~index, index} per 256-byte command. The fill goes to 0..4 MB, the write
    // windows to the 4 MB above 32 MB, so reads and writes never share a page.
    reg  [13:0] wb = 14'd0;                // burst index of the next command
    reg  [14:0] fill_n = 15'd0;            // fill bursts queued; bit 14 = all 16384
    reg  [1:0]  wpend = 2'd0;              // bursts queued in the FIFO but not yet commanded
    reg         filling = 1'b1;
    wire        mid    = (wi[4:0] != 5'd0);   // a begun burst is always finished
    wire        wr_go  = (run_wr || thr_req) && !(filling && fill_n[14]);
    wire        wr_last = wr_beat && (wi[4:0] == 5'd31);
    wire        wcmd   = (wpend != 2'd0) && !p1_mcb_cmd_full;
    assign      wr_beat = (wr_go || mid) && (wpend != 2'd2) && !p1_mcb_wr_full;
    assign p1_mcb_wr_en     = wr_beat;
    assign p1_mcb_wr_data   = {{13'd0, ~wi}, {13'd0, wi}};
    assign p1_mcb_cmd_en    = wcmd;
    assign p1_mcb_cmd_instr = 3'b000;
    assign p1_mcb_cmd_bl    = 6'd31;
    assign p1_mcb_cmd_addr  = {4'd0, ~filling, 3'd0, wb, 8'd0};
    assign fill_done = filling && fill_n[14] && !mid && (wpend == 2'd0);
    always @(posedge clk0) begin
        if (rst0 || !cal) begin
            wi <= 0; wb <= 0; wpend <= 0; filling <= 1'b1; fill_n <= 0;
        end else begin
            if (wr_beat) wi <= wi + 19'd1;
            if (wr_last && filling) fill_n <= fill_n + 15'd1;
            wpend <= wpend + {1'b0, wr_last} - {1'b0, wcmd};
            if (wcmd) wb <= wb + 14'd1;
            if (fill_done) filling <= 1'b0;
        end
    end

    // --- reader (port 0): 32-word commands, never more outstanding than the 64-word FIFO holds
    reg  [13:0] rb = 14'd0;
    reg  [18:0] ri = 19'd0;
    reg  [6:0]  out_w = 7'd0;              // words commanded and not yet read
    reg  [15:0] n_err = 0;
    reg  [15:0] now = 0, lat_max = 0, ts [0:3];
    reg  [1:0]  tw = 0, tr = 0;
    reg         chk = 1'b0;
    reg  [63:0] rdq = 0, exq = 0;
    wire        rcmd = run_rd && !p0_mcb_cmd_full && (out_w <= 7'd32);
    assign p0_mcb_cmd_en    = rcmd;
    assign p0_mcb_cmd_instr = 3'b001;
    assign p0_mcb_cmd_bl    = 6'd31;
    assign p0_mcb_cmd_addr  = {8'd0, rb, 8'd0};
    assign rd_beat      = !p0_mcb_rd_empty;
    assign p0_mcb_rd_en = rd_beat;
    always @(posedge clk0) begin
        if (rst0 || !cal) begin
            rb <= 0; ri <= 0; out_w <= 0; chk <= 1'b0; n_err <= 0; now <= 0; lat_max <= 0; tw <= 0; tr <= 0;
        end else begin
            if (rcmd) rb <= rb + 14'd1;
            if (rd_beat) ri <= ri + 19'd1;
            out_w <= out_w + (rcmd ? 7'd32 : 7'd0) - {6'd0, rd_beat};
            chk <= rd_beat;
            rdq <= p0_mcb_rd_data;
            exq <= {{13'd0, ~ri}, {13'd0, ri}};
            if (chk && rdq != exq && !(&n_err)) n_err <= n_err + 16'd1;
            // time from a command to its last word, the longest seen in the light-write window
            now <= now + 16'd1;
            if (rcmd) begin ts[tw] <= now; tw <= tw + 2'd1; end
            if (rd_beat && ri[4:0] == 5'd31) begin
                tr <= tr + 2'd1;
                if (st == S_THR && (now - ts[tr]) > lat_max) lat_max <= now - ts[tr];
            end
        end
    end
    assign error = (n_err != 0);

    // --- results, in the error records ddr_test draws; [127:64] = ~[191:128] makes every row draw
    // port 0: read word {read-only words, write-only words}; address rows: both-flat-out read words
    // (worst burst is valid only while read errors are 0; the write region is never read back)
    // port 1: read word {both-flat-out write words, light-write read words}; address rows: {read errors, worst burst}
    assign p0_error_status = {n_ro, n_wo, ~n_ro, ~n_wo, 32'd0, n_mr};
    assign p1_error_status = {n_mw, n_tr, ~n_mw, ~n_tr, 32'd0, n_err, lat_max};
endmodule
