// One Mandelbrot iteration pipeline, z <- z^2 + c, in signed fixed point (W bits, FRAC fraction bits).
// L pixels circulate in the pipeline, one iteration per clock in total. A pixel leaving the pipeline either
// retires (escaped, |z|^2 > 4, or reached maxit) and frees its slot for a new pixel, or goes round again.
// Results come out of order, tagged with the caller's id.
// Range: z stays inside +-8 while unescaped (|z| <= 2 implies |z^2 + c| < 4 + |c|), so the default 4.31 format
// holds every value the recurrence produces before the escape test fires.
module mandel_core #(
    parameter W    = 35,        // mul35s fixes the operand width at 35
    parameter FRAC = 31,
    parameter IDW  = 21,
    parameter ITW  = 16,
    parameter MS   = 6          // mul35s latency
) (
    input  wire                  clk,
    input  wire                  rst,
    input  wire [ITW-1:0]        maxit,
    // new pixel
    input  wire                  in_valid,
    output wire                  in_ready,
    input  wire signed [W-1:0]   in_cx,
    input  wire signed [W-1:0]   in_cy,
    input  wire [IDW-1:0]        in_id,
    // result
    output reg                   out_valid,
    output reg  [IDW-1:0]        out_id,
    output reg  [ITW-1:0]        out_iter,
    output reg                   out_inside,    // reached maxit without escaping
    output reg  [8:0]            out_mag        // escaped: |z|^2 in units of 1/8, below 64
);
    localparam L  = 1 + MS + 2;                 // operand registers, multiplier stages, two add stages
    localparam PW = 2 * W;
    localparam MW = FRAC + 8;                   // |z|^2 < 64 while unescaped: 6 integer bits plus sign and margin

    // ---- ring entry: the slot coming out of the pipeline this clock ----
    wire                 r_valid;
    wire signed [W-1:0]  r_zx, r_zy, r_cx, r_cy;
    wire [ITW-1:0]       r_iter;
    wire [IDW-1:0]       r_id;
    wire                 r_esc;
    wire [8:0]           r_mag;
    wire                 r_retire;              // registered in the last add stage

    assign in_ready = !r_valid || r_retire;
    wire take = in_valid && in_ready;

    always @(posedge clk) begin
        out_valid  <= r_retire && !rst;
        out_id     <= r_id;
        out_iter   <= r_iter;
        out_inside <= !r_esc;
        out_mag    <= r_mag;
    end

    // ---- stage 0: operand registers (absorbed into the DSP A/B registers) ----
    reg                 s_valid;
    reg signed [W-1:0]  s_zx, s_zy, s_cx, s_cy;
    reg [ITW-1:0]       s_iter;
    reg [IDW-1:0]       s_id;
    always @(posedge clk) begin
        if (rst) begin
            s_valid <= 1'b0;
        end else if (take) begin          // fresh pixel: z0 = 0, iteration 0
            s_valid <= 1'b1;
            s_zx <= 0; s_zy <= 0; s_cx <= in_cx; s_cy <= in_cy; s_iter <= 0; s_id <= in_id;
        end else if (r_valid && !r_retire) begin
            s_valid <= 1'b1;
            s_zx <= r_zx; s_zy <= r_zy; s_cx <= r_cx; s_cy <= r_cy; s_iter <= r_iter + 1'b1; s_id <= r_id;
        end else begin
            s_valid <= 1'b0;
        end
    end

    // ---- multipliers on DSP48A1 (mul35s), MS clocks ----
    wire signed [PW-1:0] pxx, pyy, pxy;
    mul35s #(.SQUARE(1)) u_xx (.clk(clk), .a(s_zx), .b(s_zx), .p(pxx));
    mul35s #(.SQUARE(1)) u_yy (.clk(clk), .a(s_zy), .b(s_zy), .p(pyy));
    mul35s #(.SQUARE(0)) u_xy (.clk(clk), .a(s_zx), .b(s_zy), .p(pxy));
    // sideband carried alongside
    reg                 d_valid [0:MS-1];
    reg signed [W-1:0]  d_cx    [0:MS-1];
    reg signed [W-1:0]  d_cy    [0:MS-1];
    reg [ITW-1:0]       d_iter  [0:MS-1];
    reg [IDW-1:0]       d_id    [0:MS-1];
    integer k;
    always @(posedge clk) begin
        d_valid[0] <= s_valid & ~rst; d_cx[0] <= s_cx; d_cy[0] <= s_cy; d_iter[0] <= s_iter; d_id[0] <= s_id;
        for (k = 1; k < MS; k = k + 1) begin
            d_valid[k] <= d_valid[k-1] & ~rst;
            d_cx[k] <= d_cx[k-1]; d_cy[k] <= d_cy[k-1]; d_iter[k] <= d_iter[k-1]; d_id[k] <= d_id[k-1];
        end
    end

    // ---- add stages: z' = (x^2 - y^2 + cx, 2xy + cy), escape test on the current z ----
    wire signed [MW-1:0] sxx = pxx[FRAC +: MW];          // floor(x^2 / 2^FRAC)
    wire signed [MW-1:0] syy = pyy[FRAC +: MW];
    wire signed [W-1:0]  sxy2 = pxy[FRAC-1 +: W];        // floor(2xy / 2^FRAC)
    wire signed [MW:0]   mag = sxx + syy;
    localparam [MW:0] FOUR = {1'b1, {(FRAC + 2){1'b0}}};   // 4.0; written as bits, 4 << 31 overflows a 32-bit integer

    // first: the sums
    reg                 b_valid, b_last;
    reg signed [MW:0]   b_mag;
    reg signed [W-1:0]  b_dx, b_zy, b_cx, b_cy;
    reg [ITW-1:0]       b_iter;
    reg [IDW-1:0]       b_id;
    always @(posedge clk) begin
        b_valid <= d_valid[MS-1] & ~rst;
        b_mag   <= mag;
        b_dx    <= sxx[W-1:0] - syy[W-1:0];
        b_zy    <= sxy2 + d_cy[MS-1];
        b_last  <= (d_iter[MS-1] == maxit);
        b_cx    <= d_cx[MS-1]; b_cy <= d_cy[MS-1]; b_iter <= d_iter[MS-1]; b_id <= d_id[MS-1];
    end

    // second: the escape compare, the +cx, and the retire decision that steers the operand registers
    reg                 a_valid, a_esc;
    reg [8:0]           a_mag;
    (* MAX_FANOUT = "24" *) reg a_retire;
    reg signed [W-1:0]  a_zx, a_zy, a_cx, a_cy;
    reg [ITW-1:0]       a_iter;
    reg [IDW-1:0]       a_id;
    wire b_esc = (b_mag > $signed({1'b0, FOUR}));
    always @(posedge clk) begin
        a_valid  <= b_valid & ~rst;
        a_esc    <= b_esc;
        a_mag    <= b_mag[FRAC-3 +: 9];
        a_retire <= b_valid & ~rst & (b_esc | b_last);
        a_zx     <= b_dx + b_cx;
        a_zy     <= b_zy;
        a_cx     <= b_cx; a_cy <= b_cy; a_iter <= b_iter; a_id <= b_id;
    end

    assign r_valid = a_valid;
    assign r_zx = a_zx;  assign r_zy = a_zy;
    assign r_cx = a_cx;  assign r_cy = a_cy;
    assign r_iter = a_iter; assign r_id = a_id; assign r_esc = a_esc; assign r_mag = a_mag;
    assign r_retire = a_retire;
endmodule
