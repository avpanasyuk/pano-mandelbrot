// Mandelbrot fly-through on the Pano G2: renderer (150 MHz) -> double framebuffer in block RAM -> 5x scanout at
// 1080p60 through both CH7301s. No CPU, no DDR2.
module mandel_top (
    input  wire        SYSCLK,          // the PHY's 125CLK pin: 25 MHz while the PHY is in reset
    output wire        GMII_RST_,       // held low, which pins SYSCLK at 25 MHz
    output wire        LED_RED,
    output wire        LED_GREEN,
    output wire        LED_BLUE,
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
    output wire [11:0] HDMI_D
);
    parameter NCORE = 16;
    parameter RENDER_IDLE = 0;          // 1: renderer held in reset, the video path alone (a load-coupling test)
    // Four 34 s phases, to find how the running cores disturb the DVI link (LED red / red+green / green / off):
    // 1: cores at 150.0 MHz, in reset, at the pixel clock (148.6 MHz), at 150.0 MHz; the first three grey, the last the real
    //    picture (which also keeps the renderer from being trimmed as unused)
    // 2: all / half / a quarter / none of the cores working, at 150.0 MHz. Grey, with a white marker at the top left
    //    (a blackout shows as its loss) and a 64x64 window of the real picture, which keeps the renderer alive
    parameter AB_TEST = 0;

    // --- 25 MHz domain: power-up reset, Chrontel reset release, I2C setup ---
    reg [15:0] por = 16'd0;
    always @(posedge SYSCLK) if (por != 16'hffff) por <= por + 16'd1;
    wire rst25 = (por != 16'hffff);
    assign DVI_RESET_  = ~rst25;
    assign HDMI_RESET_ = ~rst25;
    assign GMII_RST_   = 1'b0;

    wire scl_oe, sda_oe, i2c_done, i2c_nack;
    ch7301_init u_i2c (
        .clk(SYSCLK), .rst(rst25), .scl_oe(scl_oe), .sda_oe(sda_oe), .sda_in(DVI_SPD),
        .done(i2c_done), .nack(i2c_nack));
    assign DVI_SPC = scl_oe ? 1'b0 : 1'bz;
    assign DVI_SPD = sda_oe ? 1'b0 : 1'bz;

    reg  ab_idle = 1'b0, ab_sel = 1'b0; // pixel domain, quasi-static
    // --- render clock: PLL 25 MHz x 30 / 5 = 150 MHz (VCO 750 MHz). An all-interior frame at the deepest
    // maxit (~430) is 35 M iterations, 14.6 ms on 16 cores: inside one 60 Hz frame. ---
    wire pll_fb, pll_out, pll_locked, rclk;
    PLL_BASE #(
        .CLKIN_PERIOD   (40.0),
        .DIVCLK_DIVIDE  (1),
        .CLKFBOUT_MULT  (30),
        .CLKOUT0_DIVIDE (5),
        .COMPENSATION   ("INTERNAL")
    ) u_pll (
        .CLKIN(SYSCLK), .CLKFBIN(pll_fb), .CLKFBOUT(pll_fb), .RST(rst25),
        .CLKOUT0(pll_out), .CLKOUT1(), .CLKOUT2(), .CLKOUT3(), .CLKOUT4(), .CLKOUT5(), .LOCKED(pll_locked));
    wire clk_raw;
    generate if (AB_TEST != 0) begin : g_rmux
        BUFGMUX #(.CLK_SEL_TYPE("SYNC")) u_rclk (.I0(pll_out), .I1(clk_raw), .S(ab_sel), .O(rclk));
    end else begin : g_rbuf
        BUFG u_rclk (.I(pll_out), .O(rclk));
    end endgenerate

    (* ASYNC_REG = "TRUE" *) reg [1:0] rlock = 2'b00;
    always @(posedge rclk) rlock <= {rlock[0], pll_locked};
    (* ASYNC_REG = "TRUE" *) reg [1:0] abn_s = 2'b00;
    always @(posedge rclk) abn_s <= {abn_s[0], ab_idle};
    wire rstr = ~rlock[1] | (RENDER_IDLE != 0) | ((AB_TEST == 1) & abn_s[1]);
    reg  [NCORE-1:0] core_mask = {NCORE{1'b1}};   // pixel domain, quasi-static
    (* ASYNC_REG = "TRUE" *) reg [NCORE-1:0] cm0 = {NCORE{1'b1}}, cm1 = {NCORE{1'b1}};
    always @(posedge rclk) begin cm0 <= core_mask; cm1 <= cm0; end
    wire [NCORE-1:0] core_en = (AB_TEST == 2) ? cm1 : {NCORE{1'b1}};

    // --- pixel domain ---
    wire clk0, clk90, clk180, clk270, locked, stopped;
    video_clocks u_clk (.sysclk_25(SYSCLK), .clk0(clk0), .clk90(clk90), .clk180(clk180), .clk270(clk270),
                        .clk_raw(clk_raw), .locked(locked), .stopped(stopped));

    (* ASYNC_REG = "TRUE" *) reg [1:0] lock_sync = 2'b00;
    always @(posedge clk0) lock_sync <= {lock_sync[0], locked & ~stopped};
    wire rstp = ~lock_sync[1];

    wire [11:0] x; wire [10:0] y; wire hs_t, vs_t, de_t, fs;
    video_timing u_tim (.clk(clk0), .rst(rstp), .x(x), .y(y), .hsync(hs_t), .vsync(vs_t), .de(de_t), .frame_start(fs));

    reg [9:0] frame = 10'd0;
    always @(posedge clk0) if (fs) frame <= frame + 10'd1;

    reg [12:0] abcnt = 13'd0;           // 2048 frames per phase, 34 s
    wire [1:0] ab_ph = abcnt[12:11];
    always @(posedge clk0) begin
        if (fs) abcnt <= abcnt + 13'd1;
        ab_idle <= (ab_ph == 2'd1);
        ab_sel  <= (AB_TEST == 1) & (ab_ph == 2'd2);
        core_mask <= (ab_ph == 2'd3) ? {NCORE{1'b0}} : {NCORE{1'b1}} >> ((ab_ph == 2'd0) ? 0 : (ab_ph == 2'd1) ? NCORE / 2 : 3 * NCORE / 4);
    end

    // --- renderer and the swap handshake: req toggles in rclk, the display flips its front buffer at its next
    // vertical sync and toggles ack back ---
    wire fb_we, fb_buf, swap_req; wire [16:0] fb_addr; wire [15:0] fb_data, frames;
    (* ASYNC_REG = "TRUE" *) reg [2:0] ack_s = 3'b000;
    renderer #(.NCORE(NCORE)) u_ren (
        .clk(rclk), .rst(rstr), .fb_we(fb_we), .fb_buf(fb_buf), .fb_addr(fb_addr), .fb_data(fb_data),
        .core_en(core_en), .swap_req(swap_req), .swap_ack(ack_s[1]), .frames(frames));

    // the flip happens at the rising edge of vsync, deep in vertical blanking, so no visible pixel is in the
    // scanout's read pipeline when front changes
    // while the renderer is in reset (swap_req 0, back buffer 1) the display shows buffer 0 and ack is 0, so a
    // render-PLL relock cannot leave front == back
    (* ASYNC_REG = "TRUE" *) reg [1:0] req_s = 2'b00, rr_s = 2'b11;
    reg       front = 1'b0, ack = 1'b0, vs_q = 1'b0;
    always @(posedge clk0) begin
        req_s <= {req_s[0], swap_req};
        rr_s  <= {rr_s[0], rstr};
        vs_q  <= vs_t;
        if (rr_s[1]) begin
            front <= 1'b0;
            ack   <= 1'b0;
        end else if (vs_t && !vs_q && req_s[1] != ack) begin
            front <= ~front;
            ack   <= req_s[1];
        end
    end
    always @(posedge rclk) ack_s <= {ack_s[1:0], ack};

    wire rbuf; wire [16:0] raddr; wire [15:0] rdata;
    fb u_fb (.wclk(rclk), .we(fb_we), .wbuf(fb_buf), .waddr(fb_addr), .wdata(fb_data),
             .rclk(clk0), .rbuf(rbuf), .raddr(raddr), .rdata(rdata));

    wire hs, vs, de; wire [7:0] r, g, b;
    scanout u_so (.clk(clk0), .x(x), .y(y), .hs_in(hs_t), .vs_in(vs_t), .de_in(de_t), .front(front),
                  .phase(frame[9:2]), .rd_buf(rbuf), .rd_addr(raddr), .rd_data(rdata),
                  .hs(hs), .vs(vs), .de(de), .r(r), .g(g), .b(b));

    reg  [23:0] ab_rgb;
    always @(posedge clk0) ab_rgb <= 24'h606060;
    wire ab_win  = (x[11:6] == 6'd20) & (y[10:6] == 5'd8);      // a few pixels off the delayed picture, which does not matter
    wire ab_mark = (AB_TEST == 2) & (x[11:7] == 5'd0) & (y[10:7] == 4'd0);
    wire ab_real = (AB_TEST == 0) | ((AB_TEST == 1) ? (ab_ph == 2'd3) : ab_win);
    wire [23:0] ab_px = {24{de}} & (ab_mark ? 24'hffffff : ab_rgb);
    wire [7:0] pr = ab_real ? r : ab_px[23:16];
    wire [7:0] pg = ab_real ? g : ab_px[15:8];
    wire [7:0] pb = ab_real ? b : ab_px[7:0];

    // one register stage per pad set: the DVI and micro-HDMI pins sit in banks on opposite sides of the die.
    // Not merged, and not folded with the pad registers into shift registers (xst then merges the SRLs).
    (* equivalent_register_removal = "no", shreg_extract = "no" *) reg [26:0] po_dvi, po_hdmi;
    always @(posedge clk0) begin
        po_dvi  <= {hs, vs, de, pr, pg, pb};
        po_hdmi <= {hs, vs, de, pr, pg, pb};
    end

    chrontel_pads u_pads (
        .clk0(clk0), .clk90(clk90), .clk180(clk180), .clk270(clk270),
        .hsync(po_dvi[26]), .vsync(po_dvi[25]), .de(po_dvi[24]), .r(po_dvi[23:16]), .g(po_dvi[15:8]), .b(po_dvi[7:0]),
        .xclk_p(DVI_XCLK_P), .xclk_n(DVI_XCLK_N), .h(DVI_H), .v(DVI_V), .d_e(DVI_DE), .d(DVI_D));

    chrontel_pads u_pads_hdmi (
        .clk0(clk0), .clk90(clk90), .clk180(clk180), .clk270(clk270),
        .hsync(po_hdmi[26]), .vsync(po_hdmi[25]), .de(po_hdmi[24]), .r(po_hdmi[23:16]), .g(po_hdmi[15:8]),
        .b(po_hdmi[7:0]),
        .xclk_p(HDMI_XCLK_P), .xclk_n(), .h(HDMI_H), .v(HDMI_V), .d_e(HDMI_DE), .d(HDMI_D));

    // clock health, latched in the 25 MHz domain once each clock has first locked: a lost pixel clock breaks the
    // DVI signal (the monitor blanks while it re-locks), a lost render PLL restarts the renderer
    (* ASYNC_REG = "TRUE" *) reg [1:0] pix_ok_s = 2'b00, ren_ok_s = 2'b00;
    reg pix_seen = 1'b0, pix_lost = 1'b0, ren_seen = 1'b0, ren_lost = 1'b0;
    reg [23:0] hb = 24'd0;
    always @(posedge SYSCLK) begin
        pix_ok_s <= {pix_ok_s[0], locked & ~stopped};
        ren_ok_s <= {ren_ok_s[0], pll_locked};
        if (pix_ok_s[1]) pix_seen <= 1'b1; else if (pix_seen) pix_lost <= 1'b1;
        if (ren_ok_s[1]) ren_seen <= 1'b1; else if (ren_seen) ren_lost <= 1'b1;
        hb <= hb + 24'd1;
    end

    // green: both Chrontels acknowledged. red steady: an I2C byte was not acknowledged, or the pixel clock lost lock
    // since power-up; red blinking: the render PLL lost lock.
    // (AB_TEST: the phase instead)
    assign LED_GREEN = (AB_TEST != 0) ? (ab_ph == 2'd1 || ab_ph == 2'd2) : i2c_done & ~i2c_nack;
    assign LED_RED   = (AB_TEST != 0) ? (ab_ph == 2'd0 || ab_ph == 2'd1) : i2c_nack | pix_lost | (ren_lost & hb[23]);
    assign LED_BLUE  = 1'b0;                // too dim to see beside green
endmodule
