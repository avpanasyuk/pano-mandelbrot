// 35 x 35 signed multiplier on DSP48A1 slices, fixed latency LAT = 6 from a/b to p.
// a = aH * 2^17 + aL with aH signed 18 bits and aL unsigned 17 bits (zero-extended into the 18-bit signed port).
// p = aH*bH * 2^34 + aL*bL + (aH*bL + aL*bH) * 2^17. aL*bL < 2^34, so {aH*bH, aL*bL} is exact and one fabric
// add remains, split at bit 35 into two registered halves. SQUARE = 1 (a == b) shares the cross term: 3 DSPs.
// Pipeline: 1 DSP A1/B1 regs, 2 MREG, 3 PREG, 4 cross-term sum, 5 low half, 6 high half.
module mul35s #(
    parameter SQUARE = 0
) (
    input  wire               clk,
    input  wire signed [34:0] a,
    input  wire signed [34:0] b,
    output wire signed [69:0] p
);
    localparam LAT = 6;

    wire signed [17:0] aH = a[34:17], bH = b[34:17];
    wire        [17:0] aL = {1'b0, a[16:0]}, bL = {1'b0, b[16:0]};

    wire [47:0] p_hh, p_ll, p_hl, p_lh;

    dsp_mul u_hh (.clk(clk), .a(aH), .b(bH), .p(p_hh));
    dsp_mul u_ll (.clk(clk), .a(aL), .b(bL), .p(p_ll));
    dsp_mul u_hl (.clk(clk), .a(aH), .b(bL), .p(p_hl));
    generate if (!SQUARE) begin : g_lh
        dsp_mul u_lh (.clk(clk), .a(aL), .b(bH), .p(p_lh));
    end else begin : g_sq
        assign p_lh = p_hl;
    end endgenerate

    // stage 4: cross term (signed, |aH*bL| < 2^34, so the sum fits 36 bits); concatenate the exact part
    reg signed [36:0] cross;
    reg        [69:0] cat;
    always @(posedge clk) begin
        cross <= $signed(p_hl[35:0]) + $signed(p_lh[35:0]);
        cat   <= {p_hh[35:0], p_ll[33:0]};
    end
    wire [69:0] cross_sh = {{16{cross[36]}}, cross, 17'b0};

    // stage 5: low 35 bits with carry out; stage 6: high 35 bits
    reg  [35:0] lo;
    reg  [34:0] cat_hi, x_hi;
    always @(posedge clk) begin
        lo     <= {1'b0, cat[34:0]} + {1'b0, cross_sh[34:0]};
        cat_hi <= cat[69:35];
        x_hi   <= cross_sh[69:35];
    end
    reg [34:0] hi, lo_q;
    always @(posedge clk) begin
        hi   <= cat_hi + x_hi + lo[35];
        lo_q <= lo[34:0];
    end
    assign p = {hi, lo_q};
endmodule

// One DSP48A1 as a registered 18 x 18 signed multiplier: A1/B1 input registers, MREG, PREG, P = M.
module dsp_mul (
    input  wire        clk,
    input  wire [17:0] a,
    input  wire [17:0] b,
    output wire [47:0] p
);
    DSP48A1 #(
        .A0REG(0), .A1REG(1), .B0REG(0), .B1REG(1), .CARRYINREG(0), .CARRYINSEL("OPMODE5"),
        .CARRYOUTREG(0), .CREG(0), .DREG(0), .MREG(1), .OPMODEREG(0), .PREG(1), .RSTTYPE("SYNC")
    ) u (
        .CLK(clk),
        .A(a), .B(b), .C(48'd0), .D(18'd0), .PCIN(48'd0), .CARRYIN(1'b0),
        .OPMODE(8'b0000_0001),               // X = M, Z = 0, no pre-adder, post-adder add
        .CEA(1'b1), .CEB(1'b1), .CEC(1'b0), .CED(1'b0), .CEM(1'b1), .CEP(1'b1), .CEOPMODE(1'b0), .CECARRYIN(1'b0),
        .RSTA(1'b0), .RSTB(1'b0), .RSTC(1'b0), .RSTD(1'b0), .RSTM(1'b0), .RSTP(1'b0), .RSTOPMODE(1'b0), .RSTCARRYIN(1'b0),
        .P(p), .M(), .PCOUT(), .BCOUT(), .CARRYOUT(), .CARRYOUTF()
    );
endmodule
