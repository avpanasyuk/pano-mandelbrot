// Chrontel CH7301 12-bit DDR input, as on the Pano G2 (Verbeure's ChrontelPads.scala, proven on this board).
// Rising half of a pixel: {G[3:0], B[7:0]}; falling half: {R[7:0], G[7:4]}. XCLK is centred in the data eye.
module chrontel_pads (
    input  wire        clk0,
    input  wire        clk90,
    input  wire        clk180,
    input  wire        clk270,
    input  wire        hsync,
    input  wire        vsync,
    input  wire        de,
    input  wire [7:0]  r,
    input  wire [7:0]  g,
    input  wire [7:0]  b,
    output wire        xclk_p,
    output wire        xclk_n,
    output wire        h,
    output wire        v,
    output wire        d_e,
    output wire [11:0] d
);
    (* KEEP = "TRUE", equivalent_register_removal = "no", shreg_extract = "no" *) reg hs_q, vs_q, de_q;
    (* KEEP = "TRUE", equivalent_register_removal = "no", shreg_extract = "no" *) reg [7:0] r_q, g_q, b_q;
    always @(posedge clk0) begin
        hs_q <= hsync; vs_q <= vsync; de_q <= de;
        r_q  <= r;     g_q  <= g;     b_q  <= b;
    end

    wire [11:0] d_rise = {g_q[3:0], b_q};
    wire [11:0] d_fall = {r_q, g_q[7:4]};

    ODDR2 #(.DDR_ALIGNMENT("C0"), .SRTYPE("ASYNC")) u_xp
        (.Q(xclk_p), .C0(clk90), .C1(clk270), .CE(1'b1), .D0(1'b1), .D1(1'b0), .R(1'b0), .S(1'b0));
    ODDR2 #(.DDR_ALIGNMENT("C0"), .SRTYPE("ASYNC")) u_xn
        (.Q(xclk_n), .C0(clk90), .C1(clk270), .CE(1'b1), .D0(1'b0), .D1(1'b1), .R(1'b0), .S(1'b0));
    ODDR2 #(.DDR_ALIGNMENT("C0"), .SRTYPE("ASYNC")) u_h
        (.Q(h),   .C0(clk0), .C1(clk180), .CE(1'b1), .D0(hs_q), .D1(hs_q), .R(1'b0), .S(1'b0));
    ODDR2 #(.DDR_ALIGNMENT("C0"), .SRTYPE("ASYNC")) u_v
        (.Q(v),   .C0(clk0), .C1(clk180), .CE(1'b1), .D0(vs_q), .D1(vs_q), .R(1'b0), .S(1'b0));
    ODDR2 #(.DDR_ALIGNMENT("C0"), .SRTYPE("ASYNC")) u_de
        (.Q(d_e), .C0(clk0), .C1(clk180), .CE(1'b1), .D0(de_q), .D1(de_q), .R(1'b0), .S(1'b0));

    genvar i;
    generate for (i = 0; i < 12; i = i + 1) begin : g_d
        ODDR2 #(.DDR_ALIGNMENT("C0"), .SRTYPE("ASYNC")) u_d
            (.Q(d[i]), .C0(clk0), .C1(clk180), .CE(1'b1), .D0(d_rise[i]), .D1(d_fall[i]), .R(1'b0), .S(1'b0));
    end endgenerate
endmodule
