// M2 static keyframe on the panel: one core fills a keyframe in DDR2, then the resampler shows it zooming in and out.
// FULL = 1: NCORE cores draw the keyframes of an endless zoom (m2_seq, m2_render) instead of the one static keyframe.
// WTEST = 1: then a write-load and byte-mask test (m2_wload) runs beside the display; LEDs: see bad, late, lt_step below.
// Everything but the Chrontel setup runs on the pixel clock, the DDR2 user ports included.
// LEDs: red and green while waiting for DDR2 calibration or filling; then green, or red once a fault was seen (latched:
// underrun, a row outside the keyframe, an I2C byte not acknowledged, or the pixel clock stopped).
// DZ22 defined: the Fujitsu DZ22-2, which has no LEDs but needs a status code on PWR_STATUS to power its LCD;
// both outputs then run the LCD's native 1680x1050 instead of 1080p.
module m2_top #(parameter WTEST = 0, FULL = 0, NCORE = 16) (
    input  wire        SYSCLK,          // the PHY's 125CLK pin: 25 MHz while the PHY is in reset
    output wire        GMII_RST_,
    output wire        LED_RED,
    output wire        LED_GREEN,
    output wire        LED_BLUE,
`ifdef DZ22
    output wire [3:0]  PWR_STATUS,
`endif
    inout  wire        DVI_SPC,
    inout  wire        DVI_SPD,
    output wire        DVI_RESET_,
    output wire        DVI_XCLK_P,
    output wire        DVI_XCLK_N,
    output wire        DVI_H,
    output wire        DVI_V,
    output wire        DVI_DE,
    output wire [11:0] DVI_D,
    output wire        HDMI_RESET_,
    output wire        HDMI_XCLK_P,
    output wire        HDMI_H,
    output wire        HDMI_V,
    output wire        HDMI_DE,
    output wire [11:0] HDMI_D,
    inout  wire [15:0] mcb1_dram_dq,
    output wire [12:0] mcb1_dram_a,
    output wire [1:0]  mcb1_dram_ba,
    output wire        mcb1_dram_ras_n, mcb1_dram_cas_n, mcb1_dram_we_n, mcb1_dram_odt, mcb1_dram_cke, mcb1_dram_dm, mcb1_dram_udm,
    inout  wire        mcb1_dram_dqs, mcb1_dram_dqs_n, mcb1_dram_udqs, mcb1_dram_udqs_n,
    output wire        mcb1_dram_ck, mcb1_dram_ck_n,
    inout  wire        mcb1_rzq,
    inout  wire [15:0] mcb3_dram_dq,
    output wire [12:0] mcb3_dram_a,
    output wire [1:0]  mcb3_dram_ba,
    output wire        mcb3_dram_ras_n, mcb3_dram_cas_n, mcb3_dram_we_n, mcb3_dram_odt, mcb3_dram_cke, mcb3_dram_dm, mcb3_dram_udm,
    inout  wire        mcb3_dram_dqs, mcb3_dram_dqs_n, mcb3_dram_udqs, mcb3_dram_udqs_n,
    output wire        mcb3_dram_ck, mcb3_dram_ck_n,
    inout  wire        mcb3_rzq
);
`ifdef DZ22
    // The LCD's preferred mode, detailed timing 1 of its EDID (github.com/skiphansen/panog2_dz22, README.md): 1680x1050 at
    // 59.95 Hz, 146.25 MHz = 25 x 117/20 exactly, 2240 x 1089 total, hsync negative, vsync positive.
    localparam CK_MULT = 117, CK_DIV = 20;
    localparam real CK_NS = 6.838;
    localparam H_ACT = 1680, H_FP = 104, H_SYNC = 176, H_TOT = 2240, HS_POS = 0;
    localparam V_ACT = 1050, V_FP = 3,   V_SYNC = 6,   V_TOT = 1089, VS_POS = 1;
`else
    // CEA-861 1080p60 (video_clocks.v, video_timing.v)
    localparam CK_MULT = 107, CK_DIV = 18;
    localparam real CK_NS = 6.729;
    localparam H_ACT = 1920, H_FP = 88, H_SYNC = 44, H_TOT = 2200, HS_POS = 1;
    localparam V_ACT = 1080, V_FP = 4,  V_SYNC = 5,  V_TOT = 1125, VS_POS = 1;
`endif
    assign GMII_RST_ = 1'b0;
    wire clk_ibufg, clk25;
    IBUFG u_ibufg (.I(SYSCLK), .O(clk_ibufg));
    BUFG  u_bufg  (.I(clk_ibufg), .O(clk25));
    reg [15:0] por = 16'd0;
    always @(posedge clk25) if (por != 16'hffff) por <= por + 16'd1;
    wire rst25 = (por != 16'hffff);
    assign DVI_RESET_  = ~rst25;
    assign HDMI_RESET_ = ~rst25;
    wire scl_oe, sda_oe, i2c_done, i2c_nack;
    ch7301_init u_i2c (.clk(clk25), .rst(rst25), .scl_oe(scl_oe), .sda_oe(sda_oe), .sda_in(DVI_SPD), .done(i2c_done), .nack(i2c_nack));
    assign DVI_SPC = scl_oe ? 1'b0 : 1'bz;
    assign DVI_SPD = sda_oe ? 1'b0 : 1'bz;

`ifdef DZ22
    // Wakes the LCD as the working 1080p test does (skiphansen/panologic-g2, branch DZ22-2_test, spinal/sw/progmem.c):
    // once the Chrontels are set up, 1 for a moment (2^23 clocks = 0.34 s), then 0.
    reg [23:0] pwr_cnt = 24'd0;
    always @(posedge clk25) if (rst25) pwr_cnt <= 24'd0; else if (i2c_done && !pwr_cnt[23]) pwr_cnt <= pwr_cnt + 24'd1;
    assign PWR_STATUS = {3'b000, i2c_done & ~pwr_cnt[23]};
`endif

    wire clk0, clk90, clk180, clk270, locked, stopped;
    video_clocks #(.MULT(CK_MULT), .DIV(CK_DIV), .PERIOD_NS(CK_NS)) u_clk (.sysclk_25(clk25), .clk0(clk0), .clk90(clk90), .clk180(clk180), .clk270(clk270), .clk_raw(), .locked(locked), .stopped(stopped));
    (* ASYNC_REG = "TRUE" *) reg [1:0] lock_sync = 2'b00;
    always @(posedge clk0) lock_sync <= {lock_sync[0], locked & ~stopped};
    wire rstp = ~lock_sync[1];

    // --- DDR2: {chip B = MCB3, chip A = MCB1}; port 0 reads the display, port 1 fills
    wire [1:0] p1_en, p1_wen, p1_ren, p1_em; wire [5:0] p1_bl [0:1]; wire [2:0] p1_in [0:1]; wire [29:0] p1_ad [0:1];
    wire [63:0] p1_wd [0:1], p1_rd [0:1]; wire [7:0] p1_wm [0:1];
    wire [1:0] cal, r_ce, r_cf, r_en, r_em, w_en, w_fu, c_en, c_fu;
    wire [11:0] r_bl; wire [59:0] r_ad; wire [127:0] r_d; wire [63:0] w_d; wire [7:0] w_m; wire [29:0] c_ad;
    pano_ddr2 u_ddr (
        .c1_sys_clk(clk25), .c1_sys_rst_i(rst25), .c1_calib_done(cal[0]), .c1_clk0(), .c1_rst0(),
        .c3_sys_clk(clk25), .c3_sys_rst_i(rst25), .c3_calib_done(cal[1]), .c3_clk0(), .c3_rst0(),
        .mcb1_dram_dq(mcb1_dram_dq), .mcb1_dram_a(mcb1_dram_a), .mcb1_dram_ba(mcb1_dram_ba), .mcb1_dram_ras_n(mcb1_dram_ras_n),
        .mcb1_dram_cas_n(mcb1_dram_cas_n), .mcb1_dram_we_n(mcb1_dram_we_n), .mcb1_dram_odt(mcb1_dram_odt), .mcb1_dram_cke(mcb1_dram_cke),
        .mcb1_dram_dm(mcb1_dram_dm), .mcb1_dram_udm(mcb1_dram_udm), .mcb1_dram_dqs(mcb1_dram_dqs), .mcb1_dram_dqs_n(mcb1_dram_dqs_n),
        .mcb1_dram_udqs(mcb1_dram_udqs), .mcb1_dram_udqs_n(mcb1_dram_udqs_n), .mcb1_dram_ck(mcb1_dram_ck), .mcb1_dram_ck_n(mcb1_dram_ck_n),
        .mcb1_rzq(mcb1_rzq),
        .mcb3_dram_dq(mcb3_dram_dq), .mcb3_dram_a(mcb3_dram_a), .mcb3_dram_ba(mcb3_dram_ba), .mcb3_dram_ras_n(mcb3_dram_ras_n),
        .mcb3_dram_cas_n(mcb3_dram_cas_n), .mcb3_dram_we_n(mcb3_dram_we_n), .mcb3_dram_odt(mcb3_dram_odt), .mcb3_dram_cke(mcb3_dram_cke),
        .mcb3_dram_dm(mcb3_dram_dm), .mcb3_dram_udm(mcb3_dram_udm), .mcb3_dram_dqs(mcb3_dram_dqs), .mcb3_dram_dqs_n(mcb3_dram_dqs_n),
        .mcb3_dram_udqs(mcb3_dram_udqs), .mcb3_dram_udqs_n(mcb3_dram_udqs_n), .mcb3_dram_ck(mcb3_dram_ck), .mcb3_dram_ck_n(mcb3_dram_ck_n),
        .mcb3_rzq(mcb3_rzq),
        .c1_p0_cmd_clk(clk0), .c1_p0_cmd_en(r_ce[0]), .c1_p0_cmd_instr(3'b001), .c1_p0_cmd_bl(r_bl[5:0]), .c1_p0_cmd_byte_addr(r_ad[29:0]),
        .c1_p0_cmd_empty(), .c1_p0_cmd_full(r_cf[0]), .c1_p0_wr_clk(clk0), .c1_p0_wr_en(1'b0), .c1_p0_wr_mask(8'd0), .c1_p0_wr_data(64'd0),
        .c1_p0_wr_full(), .c1_p0_wr_empty(), .c1_p0_wr_count(), .c1_p0_wr_underrun(), .c1_p0_wr_error(),
        .c1_p0_rd_clk(clk0), .c1_p0_rd_en(r_en[0]), .c1_p0_rd_data(r_d[63:0]), .c1_p0_rd_full(), .c1_p0_rd_empty(r_em[0]), .c1_p0_rd_count(),
        .c1_p0_rd_overflow(), .c1_p0_rd_error(),
        .c3_p0_cmd_clk(clk0), .c3_p0_cmd_en(r_ce[1]), .c3_p0_cmd_instr(3'b001), .c3_p0_cmd_bl(r_bl[11:6]), .c3_p0_cmd_byte_addr(r_ad[59:30]),
        .c3_p0_cmd_empty(), .c3_p0_cmd_full(r_cf[1]), .c3_p0_wr_clk(clk0), .c3_p0_wr_en(1'b0), .c3_p0_wr_mask(8'd0), .c3_p0_wr_data(64'd0),
        .c3_p0_wr_full(), .c3_p0_wr_empty(), .c3_p0_wr_count(), .c3_p0_wr_underrun(), .c3_p0_wr_error(),
        .c3_p0_rd_clk(clk0), .c3_p0_rd_en(r_en[1]), .c3_p0_rd_data(r_d[127:64]), .c3_p0_rd_full(), .c3_p0_rd_empty(r_em[1]), .c3_p0_rd_count(),
        .c3_p0_rd_overflow(), .c3_p0_rd_error(),
        .c1_p1_cmd_clk(clk0), .c1_p1_cmd_en(p1_en[0]), .c1_p1_cmd_instr(p1_in[0]), .c1_p1_cmd_bl(p1_bl[0]), .c1_p1_cmd_byte_addr(p1_ad[0]),
        .c1_p1_cmd_empty(), .c1_p1_cmd_full(c_fu[0]), .c1_p1_wr_clk(clk0), .c1_p1_wr_en(p1_wen[0]), .c1_p1_wr_mask(p1_wm[0]), .c1_p1_wr_data(p1_wd[0]),
        .c1_p1_wr_full(w_fu[0]), .c1_p1_wr_empty(), .c1_p1_wr_count(), .c1_p1_wr_underrun(), .c1_p1_wr_error(),
        .c1_p1_rd_clk(clk0), .c1_p1_rd_en(p1_ren[0]), .c1_p1_rd_data(p1_rd[0]), .c1_p1_rd_full(), .c1_p1_rd_empty(p1_em[0]), .c1_p1_rd_count(),
        .c1_p1_rd_overflow(), .c1_p1_rd_error(),
        .c3_p1_cmd_clk(clk0), .c3_p1_cmd_en(p1_en[1]), .c3_p1_cmd_instr(p1_in[1]), .c3_p1_cmd_bl(p1_bl[1]), .c3_p1_cmd_byte_addr(p1_ad[1]),
        .c3_p1_cmd_empty(), .c3_p1_cmd_full(c_fu[1]), .c3_p1_wr_clk(clk0), .c3_p1_wr_en(p1_wen[1]), .c3_p1_wr_mask(p1_wm[1]), .c3_p1_wr_data(p1_wd[1]),
        .c3_p1_wr_full(w_fu[1]), .c3_p1_wr_empty(), .c3_p1_wr_count(), .c3_p1_wr_underrun(), .c3_p1_wr_error(),
        .c3_p1_rd_clk(clk0), .c3_p1_rd_en(p1_ren[1]), .c3_p1_rd_data(p1_rd[1]), .c3_p1_rd_full(), .c3_p1_rd_empty(p1_em[1]), .c3_p1_rd_count(),
        .c3_p1_rd_overflow(), .c3_p1_rd_error());

    (* ASYNC_REG = "TRUE" *) reg [1:0] cal_s0 = 2'b00, cal_s1 = 2'b00;
    reg cal_all = 1'b0;
    always @(posedge clk0) begin cal_s0 <= cal; cal_s1 <= cal_s0; cal_all <= &cal_s1; end

    wire filled, newf, rec_valid, flush; wire [143:0] rec; wire [25:0] base;
    wire [1:0] fr_wen, fr_cen; wire [127:0] fr_wd; wire [15:0] fr_wm; wire [59:0] fr_ca;
    generate if (FULL) begin : full
        wire rstart, rdone; wire [25:0] rbase; wire signed [44:0] rx, ry, rd; wire [15:0] rmax;
        m2_seq #(.DB0(45'h0be85a214), .DB1(45'h086b82aae)) u_seq (.clk(clk0), .rst(rstp), .go(cal_all), .newf(newf), .rec_valid(rec_valid),
            .rec(rec), .flush(flush), .base(base), .ready(filled), .hold(), .r_start(rstart), .r_done(rdone), .r_base(rbase),
            .r_x0(rx), .r_y0(ry), .r_d(rd), .r_maxit(rmax));
        m2_render #(.NCORE(NCORE)) u_ren (.clk(clk0), .rst(rstp), .start(rstart), .done(rdone), .base(rbase), .x0(rx), .y0(ry), .d(rd),
            .maxit(rmax), .wr_en(fr_wen), .wr_data(fr_wd), .wr_mask(fr_wm), .wr_full(w_fu), .cmd_en(fr_cen), .cmd_addr(fr_ca), .cmd_full(c_fu));
        assign w_en = 2'b00; assign c_en = 2'b00; assign w_d = 64'd0; assign w_m = 8'd0; assign c_ad = 30'd0;
    end else begin : fill
        assign rec_valid = 1'b0; assign rec = 144'd0; assign flush = 1'b0; assign base = 26'd0;
        assign fr_wen = 2'b00; assign fr_cen = 2'b00; assign fr_wd = 128'd0; assign fr_wm = 16'd0; assign fr_ca = 60'd0;
        m2_keyfill #(.X0(35'h79ff62cb3), .Y0(35'h00e10c145), .D(35'h000001c4d), .MAXIT(16'd512)) u_fill (
        .clk(clk0), .rst(rstp), .start(cal_all), .done(filled), .wr_en(w_en), .wr_data(w_d), .wr_mask(w_m), .wr_full(w_fu),
        .cmd_en(c_en), .cmd_addr(c_ad), .cmd_full(c_fu));
    end endgenerate

    // port 1: the filler, then (WTEST) one load test per chip
    wire [1:0] lt_bad, lt_late; wire [3:0] lt_step [0:1];
    genvar pg;
    generate for (pg = 0; pg < 2; pg = pg + 1) begin : p1
        if (FULL) begin : fp
            assign p1_en[pg] = fr_cen[pg];
            assign p1_wen[pg] = fr_wen[pg];
            assign p1_wd[pg] = fr_wd[64*pg +: 64];
            assign p1_wm[pg] = fr_wm[8*pg +: 8];
            assign p1_in[pg] = 3'b000;
            assign p1_bl[pg] = 6'd0;
            assign p1_ad[pg] = fr_ca[30*pg +: 30];
            assign p1_ren[pg] = 1'b0;
            assign lt_bad[pg] = 1'b0;
            assign lt_late[pg] = 1'b0;
            assign lt_step[pg] = 4'd0;
        end else if (WTEST) begin : lt
            wire wen, cen; wire [63:0] wd; wire [7:0] wm; wire [2:0] ci; wire [5:0] bl; wire [29:0] ca;
            reg own; always @(posedge clk0) own <= ~rstp & filled;
            m2_wload #(.SCR(9), .RDP(200)) u_lt (.clk(clk0), .rst(rstp), .start(own), .step(lt_step[pg]), .bad(lt_bad[pg]), .late(lt_late[pg]), .wr_en(wen),
                .wr_data(wd), .wr_mask(wm), .wr_full(w_fu[pg]), .cmd_en(cen), .cmd_instr(ci), .cmd_bl(bl), .cmd_addr(ca),
                .cmd_full(c_fu[pg]), .rd_en(p1_ren[pg]), .rd_empty(p1_em[pg]), .rd_data(p1_rd[pg]));
            assign p1_en[pg] = own ? cen : c_en[pg];
            assign p1_wen[pg] = own ? wen : w_en[pg];
            assign p1_wd[pg] = own ? wd : w_d;
            assign p1_wm[pg] = own ? wm : w_m;
            assign p1_in[pg] = own ? ci : 3'b000;
            assign p1_bl[pg] = own ? bl : 6'd0;
            assign p1_ad[pg] = own ? ca : c_ad;
        end else begin : plain
            assign p1_en[pg] = c_en[pg];
            assign p1_wen[pg] = w_en[pg];
            assign p1_wd[pg] = w_d;
            assign p1_wm[pg] = w_m;
            assign p1_in[pg] = 3'b000;
            assign p1_bl[pg] = 6'd0;
            assign p1_ad[pg] = c_ad;
            assign p1_ren[pg] = 1'b0;
            assign lt_bad[pg] = 1'b0;
            assign lt_late[pg] = 1'b0;
            assign lt_step[pg] = 4'd0;
        end
    end endgenerate

    wire hs, vs, de, fault; wire [7:0] r, g, b;
    m2_view #(.EXT(FULL), .H_ACT(H_ACT), .H_FP(H_FP), .H_SYNC(H_SYNC), .H_TOT(H_TOT), .HS_POS(HS_POS),
        .V_ACT(V_ACT), .V_FP(V_FP), .V_SYNC(V_SYNC), .V_TOT(V_TOT), .VS_POS(VS_POS)) u_view (.clk(clk0), .rst(rstp), .ready(filled), .newf(newf), .rec_valid(rec_valid), .flush(flush), .rec(rec), .base(base), .hs(hs), .vs(vs), .de(de), .r(r), .g(g), .b(b), .fault(fault),
        .cmd_en(r_ce), .cmd_bl(r_bl), .cmd_addr(r_ad), .cmd_full(r_cf), .rd_en(r_en), .rd_empty(r_em), .rd_data(r_d));

    // one register stage per pad set: the two ports' pins sit in banks on opposite sides of the die
    (* equivalent_register_removal = "no", shreg_extract = "no" *) reg [26:0] po_dvi, po_hdmi;
    always @(posedge clk0) begin
        po_dvi  <= {hs, vs, de, r, g, b};
        po_hdmi <= {hs, vs, de, r, g, b};
    end
    chrontel_pads u_pads (.clk0(clk0), .clk90(clk90), .clk180(clk180), .clk270(clk270),
        .hsync(po_dvi[26]), .vsync(po_dvi[25]), .de(po_dvi[24]), .r(po_dvi[23:16]), .g(po_dvi[15:8]), .b(po_dvi[7:0]),
        .xclk_p(DVI_XCLK_P), .xclk_n(DVI_XCLK_N), .h(DVI_H), .v(DVI_V), .d_e(DVI_DE), .d(DVI_D));
    chrontel_pads u_pads_hdmi (.clk0(clk0), .clk90(clk90), .clk180(clk180), .clk270(clk270),
        .hsync(po_hdmi[26]), .vsync(po_hdmi[25]), .de(po_hdmi[24]), .r(po_hdmi[23:16]), .g(po_hdmi[15:8]), .b(po_hdmi[7:0]),
        .xclk_p(HDMI_XCLK_P), .xclk_n(), .h(HDMI_H), .v(HDMI_V), .d_e(HDMI_DE), .d(HDMI_D));

    (* ASYNC_REG = "TRUE" *) reg [1:0] pix_s = 2'b00, fault_s = 2'b00, fill_s = 2'b00;
    reg pix_seen = 1'b0, lost = 1'b0;
    always @(posedge clk25) begin
        pix_s   <= {pix_s[0], locked & ~stopped};
        fault_s <= {fault_s[0], fault};
        fill_s  <= {fill_s[0], filled};
        if (pix_s[1]) pix_seen <= 1'b1; else if (pix_seen) lost <= 1'b1;
    end
    wire bad = fault_s[1] | lost | i2c_nack;
    // WTEST: both LEDs blink alternately = a sample read back wrong; red and green together = writes fell behind (red blinking = and a display fault);
    // one dark blink of both per pace step at its start, so a camera log gives the pace at which a colour changed
    (* ASYNC_REG = "TRUE" *) reg [1:0] lb_s = 2'b00, ll_s = 2'b00, st_s0 = 2'b00, st_s1 = 2'b00;
    reg [1:0] st_q = 2'b00; reg [21:0] blink = 22'd0; reg [23:0] dark = 24'd0;
    always @(posedge clk25) begin
        lb_s  <= {lb_s[0], |lt_bad};
        ll_s  <= {ll_s[0], |lt_late};
        st_s0 <= lt_step[0][1:0]; st_s1 <= st_s0;
        blink <= blink + 22'd1;
        st_q  <= st_s1;
        if (st_q != st_s1) dark <= 24'd12500000; else if (dark != 0) dark <= dark - 24'd1;
    end
    wire g_on = ~fill_s[1] | (WTEST && lb_s[1] ? blink[21] : (~bad | (WTEST && ll_s[1] && !bad)));
    wire r_on = ~fill_s[1] | (WTEST && lb_s[1] ? ~blink[21] : (bad ? (WTEST && ll_s[1] ? blink[21] : 1'b1) : (WTEST && ll_s[1])));
    assign LED_GREEN = g_on & (dark == 0);
    assign LED_RED   = r_on & (dark == 0);
    assign LED_BLUE  = 1'b0;
endmodule
