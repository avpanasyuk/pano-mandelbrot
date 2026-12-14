// M2 display path for one static keyframe: video raster, frame records, row reader, palette, resampler, sRGB encoder.
// The records (frames.hex) zoom in and out between s = 1.53 and 1.0 about the keyframe's centre, 32 frames each way.
// Hex tables: scripts/m2_tables.py, scripts/m2_pal.py; they are read from the build directory.
// EXT = 1: records, base and flush come from m2_seq (newf out, rec_valid/rec/flush/base in) instead of the built-in ping-pong.
// H_*, V_*: the raster (video_timing); the records must be made for the same H_ACT x V_ACT (m2_tables.py).
module m2_view #(
    parameter NX = 2964, NY = 1668, FIRST = 31, EXT = 0,
    parameter H_ACT = 1920, H_FP = 88, H_SYNC = 44, H_TOT = 2200, HS_POS = 1,
    parameter V_ACT = 1080, V_FP = 4,  V_SYNC = 5,  V_TOT = 1125, VS_POS = 1
) (
    input  wire         clk, rst,
    input  wire         ready,              // the keyframe is in place
    output wire         newf,               // one clock per frame, in the blanking
    input  wire         rec_valid, flush,
    input  wire [143:0] rec,
    input  wire [25:0]  base,
    output reg          hs, vs, de,
    output wire [7:0]   r, g, b,
    output reg          fault,              // an underrun, a bad record or a row outside the keyframe, ever
    output wire [1:0]   cmd_en,
    output wire [11:0]  cmd_bl,
    output wire [59:0]  cmd_addr,         // chip A in the low part of each
    input  wire [1:0]   cmd_full,
    output wire [1:0]   rd_en,
    input  wire [1:0]   rd_empty,
    input  wire [127:0] rd_data
);
    localparam D = 18;                      // line_start (x = 0) to encoded pixel is 19 clocks; de_t trails x by 1
    wire [11:0] x; wire [10:0] y; wire hs_t, vs_t, de_t;
    video_timing #(.H_ACT(H_ACT), .H_FP(H_FP), .H_SYNC(H_SYNC), .H_TOT(H_TOT), .HS_POS(HS_POS),
        .V_ACT(V_ACT), .V_FP(V_FP), .V_SYNC(V_SYNC), .V_TOT(V_TOT), .VS_POS(VS_POS)) u_tim (.clk(clk), .rst(rst), .x(x), .y(y), .hsync(hs_t), .vsync(vs_t), .de(de_t), .frame_start());

    // a new record and the resampler's frame start come in the blanking, after the last displayed line
    (* ram_style = "distributed" *) reg [143:0] frames [0:31];
    initial $readmemh("frames.hex", frames);
    reg  [4:0]   idx;
    reg          up, run, fstart, lstart;
    reg  [143:0] f;
    initial begin idx = FIRST; up = 1; run = 0; fstart = 0; lstart = 0; fault = 0; end
    assign newf = (y == V_ACT + 1) && (x == 12'd0);
    always @(posedge clk) begin
        fstart <= 0;
        lstart <= run && (x == H_TOT - 1) && (y < V_ACT - 1 || y == V_TOT - 1);     // lstart is high while x = 0
        if (rst) begin idx <= FIRST; up <= 1; run <= 0; lstart <= 0; end
        else if (EXT) begin if (rec_valid) begin f <= rec; fstart <= 1; run <= 1; end end
        else if (newf && ready) begin
            f <= frames[idx]; fstart <= 1; run <= 1;
            if (up ? idx == 5'd31 : idx == 5'd0) up <= ~up;                      // the end frame shows twice
            else idx <= up ? idx + 5'd1 : idx - 5'd1;
        end
    end
    wire signed [38:0] e0x = f[143:105], e0y = f[104:66];
    wire [25:0] s = f[65:40];
    wire [9:0]  width = f[39:30];
    wire [14:0] rec0 = f[29:15], rec1 = f[14:0];

    localparam [9:0]  NG = NX / 4;
    localparam [12:0] NXV = NX, NYV = NY;
    wire rqv, rqr, cv, pv, ov, un, bad, outs;
    wire [12:0] rqrow; wire [63:0] cnt; wire [143:0] smp; wire [35:0] lin;
    m2_rowread u_rd (.clk(clk), .rst(rst), .ready(ready), .flush(EXT ? flush : 1'b0), .base(EXT ? base : 26'd0), .ng(NG), .req_valid(rqv), .req_row(rqrow), .req_ready(rqr),
        .out_valid(cv), .out_cnt(cnt), .cmd_en(cmd_en), .cmd_bl(cmd_bl), .cmd_addr(cmd_addr), .cmd_full(cmd_full),
        .rd_en(rd_en), .rd_empty(rd_empty), .rd_data(rd_data));
    m2_palette u_pal (.clk(clk), .in_valid(cv), .in_cnt(cnt), .out_valid(pv), .out_smp(smp));
    m2_resample #(.LINES(V_ACT), .PIX(H_ACT)) u_rs (.clk(clk), .rst(rst), .frame_start(fstart), .e0x(e0x), .e0y(e0y), .s(s), .width(width), .n(NXV), .rows(NYV), .ng(NG),
        .rec0(rec0), .rec1(rec1), .req_valid(rqv), .req_row(rqrow), .req_ready(rqr), .in_valid(pv), .in_smp(smp),
        .line_start(lstart), .out_valid(ov), .out_lin(lin), .underrun(un), .bad(bad), .outside(outs));
    always @(posedge clk) if (rst) fault <= 0; else if (run && (un | bad | outs)) fault <= 1;

    // linear 12 bits to sRGB 8 bits, 2 clocks
    reg ov1;
    genvar k;
    wire [23:0] rgb;
    generate for (k = 0; k < 3; k = k + 1) begin : enc
        (* rom_style = "block" *) reg [7:0] rom [0:4095];
        initial $readmemh("srgb.hex", rom);
        reg [7:0] q, q2;
        always @(posedge clk) begin q <= rom[lin[12*k +: 12]]; q2 <= ov1 ? q : 8'd0; end
        assign rgb[8*k +: 8] = q2;
    end endgenerate
    assign {b, g, r} = rgb;

    reg [D-2:0] hsd, vsd, ded;
    always @(posedge clk) begin
        ov1 <= ov;
        hsd <= {hsd[D-3:0], hs_t}; vsd <= {vsd[D-3:0], vs_t}; ded <= {ded[D-3:0], de_t};
        hs <= hsd[D-2]; vs <= vsd[D-2]; de <= ded[D-2];
    end
endmodule
