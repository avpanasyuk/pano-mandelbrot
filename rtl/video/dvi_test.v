// First DVI bring-up: 1080p60 animated test pattern through both CH7301s (DVI and micro-HDMI ports), no CPU.
// LEDs: green = both Chrontels configured and acknowledged, red = an I2C byte was not acknowledged,
// blue = toggles every 32 frames (pixel clock and raster alive).
module dvi_test (
    input  wire        SYSCLK,          // the PHY's 125CLK pin: 25 MHz while the PHY is in reset, 125 MHz once released
    output wire        GMII_RST_,       // held low, which pins SYSCLK at 25 MHz
    output wire        LED_RED,
    output wire        LED_GREEN,
    output wire        LED_BLUE,
    inout  wire        DVI_SPC,         // Chrontel I2C clock
    inout  wire        DVI_SPD,         // Chrontel I2C data
    output wire        DVI_RESET_,
    output wire        DVI_XCLK_P,
    output wire        DVI_XCLK_N,
    output wire        DVI_H,
    output wire        DVI_V,
    output wire        DVI_DE,
    output wire [11:0] DVI_D,
    output wire        HDMI_RESET_,     // second Chrontel (I2C 0x76), micro-HDMI port: no XCLK_N
    output wire        HDMI_XCLK_P,
    output wire        HDMI_H,
    output wire        HDMI_V,
    output wire        HDMI_DE,
    output wire [11:0] HDMI_D
);
    // --- 25 MHz domain: power-up reset, Chrontel reset release, I2C setup ---
    reg [15:0] por = 16'd0;            // ~2.6 ms
    always @(posedge SYSCLK) if (por != 16'hffff) por <= por + 16'd1;
    wire rst25 = (por != 16'hffff);
    assign DVI_RESET_ = ~rst25;
    assign HDMI_RESET_ = ~rst25;
    assign GMII_RST_  = 1'b0;

    wire scl_oe, sda_oe, i2c_done, i2c_nack;
    ch7301_init u_i2c (
        .clk(SYSCLK), .rst(rst25), .scl_oe(scl_oe), .sda_oe(sda_oe), .sda_in(DVI_SPD),
        .done(i2c_done), .nack(i2c_nack));
    assign DVI_SPC = scl_oe ? 1'b0 : 1'bz;
    assign DVI_SPD = sda_oe ? 1'b0 : 1'bz;

    // --- pixel domain ---
    wire clk0, clk90, clk180, clk270, locked;
    video_clocks u_clk (.sysclk_25(SYSCLK), .clk0(clk0), .clk90(clk90), .clk180(clk180), .clk270(clk270), .locked(locked));

    reg [1:0] lock_sync = 2'b00;
    always @(posedge clk0) lock_sync <= {lock_sync[0], locked};
    wire rstp = ~lock_sync[1];

    wire [11:0] x; wire [10:0] y; wire hs, vs, de, fs;
    video_timing u_tim (.clk(clk0), .rst(rstp), .x(x), .y(y), .hsync(hs), .vsync(vs), .de(de), .frame_start(fs));

    reg [9:0] frame = 10'd0;
    always @(posedge clk0) if (fs) frame <= frame + 10'd1;

    // Pattern: a scrolling diagonal rainbow over the top half, 8 colour bars over the bottom, white border.
    reg [7:0] r, g, b;
    wire [2:0]  bar  = x[10:8];                           // seven 256-px bars and a last one of 128 px
    wire [8:0]  diag = x[8:0] + y[8:0] + {frame[7:0], 1'b0};
    wire        border = (x == 0) || (x == 1919) || (y == 0) || (y == 1079);
    always @(*) begin
        if (border) begin
            r = 8'hff; g = 8'hff; b = 8'hff;
        end else if (y < 11'd540) begin
            r = diag[7:0];
            g = diag[7:0] + 8'd85;
            b = diag[7:0] + 8'd170;
        end else begin
            r = bar[2] ? 8'hff : 8'h00;
            g = bar[1] ? 8'hff : 8'h00;
            b = bar[0] ? 8'hff : 8'h00;
        end
    end

    // timing outputs are registered one clock after x/y; match the pixel path by registering it too
    reg [7:0] r_q, g_q, b_q;
    always @(posedge clk0) begin r_q <= r; g_q <= g; b_q <= b; end

    chrontel_pads u_pads (
        .clk0(clk0), .clk90(clk90), .clk180(clk180), .clk270(clk270),
        .hsync(hs), .vsync(vs), .de(de), .r(r_q), .g(g_q), .b(b_q),
        .xclk_p(DVI_XCLK_P), .xclk_n(DVI_XCLK_N), .h(DVI_H), .v(DVI_V), .d_e(DVI_DE), .d(DVI_D));

    chrontel_pads u_pads_hdmi (
        .clk0(clk0), .clk90(clk90), .clk180(clk180), .clk270(clk270),
        .hsync(hs), .vsync(vs), .de(de), .r(r_q), .g(g_q), .b(b_q),
        .xclk_p(HDMI_XCLK_P), .xclk_n(), .h(HDMI_H), .v(HDMI_V), .d_e(HDMI_DE), .d(HDMI_D));

    // LEDs (25 MHz domain for the I2C status; blue from the pixel domain)
    assign LED_GREEN = i2c_done & ~i2c_nack;
    assign LED_RED   = i2c_nack;
    assign LED_BLUE  = frame[5];
endmodule
