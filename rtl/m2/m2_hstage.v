// Column buffer and horizontal stage: vertical sums in by groups of four columns, displayed pixels out, one per clock.
// Two line buffers: the vertical stage fills wr_buf while rd_buf is read; whoever swaps them owns that order.
// Bank = column mod 4, so any three consecutive columns come from three different banks in one read.
// rd_load takes e0 for the line (pixel 0); each rd_adv clock steps to the next pixel, so the pixel of clock c is valid
// 16 clocks after the clock in which it sat in the accumulator. rd_buf, rec and the frame values hold until out_valid falls.
// Columns >= n carry zero weight (m2_foot), so what is read there does not matter.
module m2_hstage #(parameter AW = 10) (
    input  wire               clk,
    input  wire               flush,        // drop the pixels on their way out
    input  wire               in_valid, wr_buf,
    input  wire [AW-1:0]      in_addr,
    input  wire [167:0]       in_sum,
    input  wire               rd_load, rd_adv, rd_valid, rd_buf,   // rd_valid: the accumulator holds a pixel this clock
    input  wire signed [38:0] e0,
    input  wire [25:0]        s,
    input  wire [9:0]         width,
    input  wire [12:0]        n,
    input  wire [14:0]        rec,
    output wire               out_valid,
    output wire [35:0]        out_lin       // {c2, c1, c0}, 12 bits each
);
    wire [12:0] i0;
    wire [8:0]  w0, w1, w2;
    m2_foot u_foot (.clk(clk), .load(rd_load), .adv(rd_adv), .e0(e0), .s(s), .width(width), .n(n), .i0(i0), .w0(w0), .w1(w1), .w2(w2));

    // foot + 1: bank addresses; + 2: RAM; + 3: RAM output register; + 4: rotated columns
    reg [26:0] wa, wb, wc, wd;
    reg [1:0]  qa, qb, qc;
    always @(posedge clk) begin
        wa <= {w2, w1, w0}; wb <= wa; wc <= wb; wd <= wc;
        qa <= i0[1:0]; qb <= qa; qc <= qb;
    end
    wire [167:0] col;
    genvar g, k;
    generate for (g = 0; g < 4; g = g + 1) begin : bank
        (* ram_style = "block" *) reg [41:0] mem [0:(2<<AW)-1];
        reg  [AW:0]  ra;
        reg  [41:0]  rd, rdq;
        wire [1:0]   off = g - i0[1:0];
        wire [12:0]  c = i0 + {11'd0, off};    // the column of i0..i0+3 that lives in this bank
        always @(posedge clk) begin
            if (in_valid) mem[{wr_buf, in_addr}] <= in_sum[42*g +: 42];
            ra  <= {rd_buf, c[AW+1:2]};
            rd  <= mem[ra];
            rdq <= rd;
        end
        assign col[42*g +: 42] = rdq;
    end endgenerate

    reg [41:0] t0, t1, t2;
    wire [1:0] q1 = qc + 2'd1, q2 = qc + 2'd2;
    always @(posedge clk) begin
        t0 <= col[42*qc +: 42]; t1 <= col[42*q1 +: 42]; t2 <= col[42*q2 +: 42];
    end
    generate for (k = 0; k < 3; k = k + 1) begin : colour
        m2_hsum u_h (.clk(clk), .v0(t0[14*k +: 14]), .v1(t1[14*k +: 14]), .v2(t2[14*k +: 14]),
                     .w0(wd[8:0]), .w1(wd[17:9]), .w2(wd[26:18]), .rec(rec), .lin(out_lin[12*k +: 12]));
    end endgenerate

    reg [15:0] vs;
    initial vs = 0;
    always @(posedge clk) vs <= flush ? 16'd0 : {vs[14:0], rd_valid};
    assign out_valid = vs[15];
endmodule
