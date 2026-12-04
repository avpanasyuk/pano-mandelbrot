// DDR2 bring-up on the Pano G2: MIG's example design (both MCBs, each with its traffic generator writing and checking
// PRBS data over the memory) driven from the board's 25 MHz SYSCLK.
// LEDs, a 5.4 s cycle of four 1.3 s phases: chip A (MCB1) steady, dark, chip B (MCB3) blinking, dark.
// Each chip's colour: green = calibrated, no data error; red = calibrated, then a data error (latched);
// red and green together = not calibrated.
// Screen (DVI port): the first failing word per chip and port. Chip A left, chip B right; 16 columns, DQ15..DQ0:
//   rows 2-5 port 0 and rows 7-10 port 1, beat 0 on top: red = bit wrong, green = bit right, grey = no error recorded;
//   rows 12-13 and 15-16: tg_status's address for port 0 and port 1, MSB first, white = 1, blue = 0. It runs ahead of
//   the recorded data in the generator's pipeline, so it is not the address of the failing word;
//   rows 18-21 and 23-26: the word read from the memory (port 0, port 1), white = 1, blue = 0. Expected = read ^ the
//   red/green pattern.
module ddr_test (
    input  wire        SYSCLK,          // the PHY's 125CLK pin: 25 MHz while the PHY is held in reset
    output wire        GMII_RST_,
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
    inout  wire [15:0] mcb1_dram_dq,
    output wire [12:0] mcb1_dram_a,
    output wire [1:0]  mcb1_dram_ba,
    output wire        mcb1_dram_ras_n,
    output wire        mcb1_dram_cas_n,
    output wire        mcb1_dram_we_n,
    output wire        mcb1_dram_odt,
    output wire        mcb1_dram_cke,
    output wire        mcb1_dram_dm,
    output wire        mcb1_dram_udm,
    inout  wire        mcb1_dram_dqs,
    inout  wire        mcb1_dram_dqs_n,
    inout  wire        mcb1_dram_udqs,
    inout  wire        mcb1_dram_udqs_n,
    output wire        mcb1_dram_ck,
    output wire        mcb1_dram_ck_n,
    inout  wire        mcb1_rzq,
    inout  wire [15:0] mcb3_dram_dq,
    output wire [12:0] mcb3_dram_a,
    output wire [1:0]  mcb3_dram_ba,
    output wire        mcb3_dram_ras_n,
    output wire        mcb3_dram_cas_n,
    output wire        mcb3_dram_we_n,
    output wire        mcb3_dram_odt,
    output wire        mcb3_dram_cke,
    output wire        mcb3_dram_dm,
    output wire        mcb3_dram_udm,
    inout  wire        mcb3_dram_dqs,
    inout  wire        mcb3_dram_dqs_n,
    inout  wire        mcb3_dram_udqs,
    inout  wire        mcb3_dram_udqs_n,
    output wire        mcb3_dram_ck,
    output wire        mcb3_dram_ck_n,
    inout  wire        mcb3_rzq
);
    assign GMII_RST_ = 1'b0;

    wire clk_ibufg, clk25;
    IBUFG u_ibufg (.I(SYSCLK), .O(clk_ibufg));
    BUFG  u_bufg  (.I(clk_ibufg), .O(clk25));

    reg [15:0] por = 16'd0;
    always @(posedge clk25) if (por != 16'hffff) por <= por + 16'd1;
    wire rst = (por != 16'hffff);

    wire [1:0] calib_done, error;    // {MCB3, MCB1}
    wire [191:0] es_a0, es_a1, es_b0, es_b1;
    example_top u_ex (
        .calib_done(calib_done), .error(error),
        .es_c1_p0(es_a0), .es_c1_p1(es_a1), .es_c3_p0(es_b0), .es_c3_p1(es_b1),
        .c1_sys_clk(clk25), .c1_sys_rst_i(rst),
        .c3_sys_clk(clk25), .c3_sys_rst_i(rst),
        .mcb1_dram_dq(mcb1_dram_dq), .mcb1_dram_a(mcb1_dram_a), .mcb1_dram_ba(mcb1_dram_ba),
        .mcb1_dram_ras_n(mcb1_dram_ras_n), .mcb1_dram_cas_n(mcb1_dram_cas_n), .mcb1_dram_we_n(mcb1_dram_we_n),
        .mcb1_dram_odt(mcb1_dram_odt), .mcb1_dram_cke(mcb1_dram_cke), .mcb1_dram_dm(mcb1_dram_dm),
        .mcb1_dram_udm(mcb1_dram_udm), .mcb1_dram_dqs(mcb1_dram_dqs), .mcb1_dram_dqs_n(mcb1_dram_dqs_n),
        .mcb1_dram_udqs(mcb1_dram_udqs), .mcb1_dram_udqs_n(mcb1_dram_udqs_n),
        .mcb1_dram_ck(mcb1_dram_ck), .mcb1_dram_ck_n(mcb1_dram_ck_n), .mcb1_rzq(mcb1_rzq),
        .mcb3_dram_dq(mcb3_dram_dq), .mcb3_dram_a(mcb3_dram_a), .mcb3_dram_ba(mcb3_dram_ba),
        .mcb3_dram_ras_n(mcb3_dram_ras_n), .mcb3_dram_cas_n(mcb3_dram_cas_n), .mcb3_dram_we_n(mcb3_dram_we_n),
        .mcb3_dram_odt(mcb3_dram_odt), .mcb3_dram_cke(mcb3_dram_cke), .mcb3_dram_dm(mcb3_dram_dm),
        .mcb3_dram_udm(mcb3_dram_udm), .mcb3_dram_dqs(mcb3_dram_dqs), .mcb3_dram_dqs_n(mcb3_dram_dqs_n),
        .mcb3_dram_udqs(mcb3_dram_udqs), .mcb3_dram_udqs_n(mcb3_dram_udqs_n),
        .mcb3_dram_ck(mcb3_dram_ck), .mcb3_dram_ck_n(mcb3_dram_ck_n), .mcb3_rzq(mcb3_rzq));

    // calib_done and error are asynchronous to clk25 (the controllers' own clocks): synchronize, then latch an
    // error only once that controller has calibrated
    (* ASYNC_REG = "TRUE" *) reg [1:0] err_s0 = 2'b00, err_s1 = 2'b00, cal_s0 = 2'b00, cal_s1 = 2'b00;
    reg [1:0] err_l = 2'b00;
    always @(posedge clk25) begin
        err_s0 <= error;      err_s1 <= err_s0;
        cal_s0 <= calib_done; cal_s1 <= cal_s0;
        err_l  <= err_l | (err_s1 & cal_s1);
    end

    reg [26:0] cnt = 27'd0;
    always @(posedge clk25) cnt <= cnt + 27'd1;
    wire       chip = cnt[26];                          // phases 0-1: chip A, 2-3: chip B
    wire       show = ~cnt[25] & (~chip | cnt[22]);     // dark in phases 1 and 3; chip B blinks at 3 Hz
    wire       cal  = cal_s1[chip];
    wire       err  = err_l[chip];

    assign LED_GREEN = show & (~cal | ~err);
    assign LED_RED   = show & (~cal |  err);
    assign LED_BLUE  = 1'b0;

    // --- screen ---
    assign DVI_RESET_ = ~rst;
    wire scl_oe, sda_oe;
    ch7301_init u_i2c (.clk(clk25), .rst(rst), .scl_oe(scl_oe), .sda_oe(sda_oe), .sda_in(DVI_SPD), .done(), .nack());
    assign DVI_SPC = scl_oe ? 1'b0 : 1'bz;
    assign DVI_SPD = sda_oe ? 1'b0 : 1'bz;

    wire clk0, clk90, clk180, clk270, locked;
    video_clocks u_clk (.sysclk_25(clk25), .clk0(clk0), .clk90(clk90), .clk180(clk180), .clk270(clk270),
                        .locked(locked), .stopped());
    (* ASYNC_REG = "TRUE" *) reg [1:0] lock_sync = 2'b00;
    always @(posedge clk0) lock_sync <= {lock_sync[0], locked};
    wire [11:0] x; wire [10:0] y; wire hs, vs, de, fs;
    video_timing u_tim (.clk(clk0), .rst(~lock_sync[1]), .x(x), .y(y), .hsync(hs), .vsync(vs), .de(de), .frame_start(fs));

    // The error records are written once and then held, so one sample per frame is enough for the eye.
    reg [191:0] dbg_a0 = 0, dbg_a1 = 0, dbg_b0 = 0, dbg_b1 = 0;
    always @(posedge clk0) if (fs) begin dbg_a0 <= es_a0; dbg_a1 <= es_a1; dbg_b0 <= es_b0; dbg_b1 <= es_b1; end

    // 32-pixel cells: chip A in columns 4..19, chip B in columns 32..47. Five registers deep.
    wire [5:0] col = x[10:5], row = y[10:5];
    reg        sb1, in1, data1, addr1, raw1, p1_1, half1;
    reg [3:0]  bit1;                     // position from the left
    reg [1:0]  beat1;
    always @(posedge clk0) begin
        sb1   <= (col >= 6'd32);
        in1   <= (x < 12'd1920) && (x[4:0] < 5'd28) && (y[4:0] < 5'd28) &&
                 ((col >= 6'd4 && col < 6'd20) || (col >= 6'd32 && col < 6'd48));
        bit1  <= (col >= 6'd32) ? col[3:0] : col[3:0] - 4'd4;
        data1 <= (row >= 6'd2 && row <= 6'd5) || (row >= 6'd7 && row <= 6'd10);
        addr1 <= (row == 6'd12) || (row == 6'd13) || (row == 6'd15) || (row == 6'd16);
        raw1  <= (row >= 6'd18 && row <= 6'd21) || (row >= 6'd23 && row <= 6'd26);
        p1_1  <= (row >= 6'd7 && row <= 6'd10) || (row == 6'd15) || (row == 6'd16) || (row >= 6'd23);
        beat1 <= ((row >= 6'd7 && row <= 6'd10) || row >= 6'd23) ? row[1:0] - 2'd3 : row[1:0] - 2'd2;
        half1 <= (row == 6'd13) || (row == 6'd16);
    end

    reg [191:0] es2;
    reg         in2, data2, addr2, raw2, half2;
    reg [3:0]   bit2;
    reg [1:0]   beat2;
    always @(posedge clk0) begin
        es2 <= sb1 ? (p1_1 ? dbg_b1 : dbg_b0) : (p1_1 ? dbg_a1 : dbg_a0);
        in2 <= in1; data2 <= data1; addr2 <= addr1; raw2 <= raw1; half2 <= half1; bit2 <= bit1; beat2 <= beat1;
    end

    // a record is empty until the expected and the read word differ
    reg  [63:0] diff3, rd3;
    reg  [31:0] adr3;
    reg         in3, data3, addr3, raw3;
    reg  [5:0]  dsel3;
    reg  [4:0]  asel3;
    always @(posedge clk0) begin
        diff3 <= es2[127:64] ^ es2[191:128];
        rd3   <= es2[191:128];
        adr3  <= es2[31:0];
        in3 <= in2; data3 <= data2; addr3 <= addr2; raw3 <= raw2;
        dsel3 <= {beat2, 4'd15 - bit2};
        asel3 <= {~half2, 4'd15 - bit2};
    end

    reg       draw4, isd4, none4, dbit4, wbit4;
    reg [23:0] rgb = 24'd0;
    always @(posedge clk0) begin
        draw4 <= in3 & (data3 | addr3 | raw3);
        isd4  <= data3;
        none4 <= (diff3 == 64'd0);
        dbit4 <= diff3[dsel3];
        wbit4 <= raw3 ? rd3[dsel3] : adr3[asel3];
        rgb   <= !draw4 ? 24'd0 : none4 ? 24'h404040 :
                 isd4 ? (dbit4 ? 24'hff0000 : 24'h00a000) : (wbit4 ? 24'hffffff : 24'h0000a0);
    end

    // the colour trails x/y by five clocks; video_timing's syncs trail by one
    reg [3:0] hs_d = 0, vs_d = 0, de_d = 0;
    always @(posedge clk0) begin
        hs_d <= {hs_d[2:0], hs}; vs_d <= {vs_d[2:0], vs}; de_d <= {de_d[2:0], de};
    end
    chrontel_pads u_pads (
        .clk0(clk0), .clk90(clk90), .clk180(clk180), .clk270(clk270),
        .hsync(hs_d[3]), .vsync(vs_d[3]), .de(de_d[3]), .r(rgb[23:16]), .g(rgb[15:8]), .b(rgb[7:0]),
        .xclk_p(DVI_XCLK_P), .xclk_n(DVI_XCLK_N), .h(DVI_H), .v(DVI_V), .d_e(DVI_DE), .d(DVI_D));
endmodule
