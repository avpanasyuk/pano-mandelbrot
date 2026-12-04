// Horizontal stage, one colour: three vertical sums times their weights, scaled by 1/s^2, to 12-bit linear light.
// v: vertical sums, 14 bits. rec = 2^14 / s^2 (at most 2^14), from the same frame as the weights.
// Latency 9 clocks, one pixel per clock. The weights multiply in LUTs, the scale in one DSP48A1 with all its registers.
// Needs w0+w1+w2 <= 512 (m2_foot holds it there; the design reaches 394): only then does the sum fit 23 bits. It goes to the scale as 17 bits,
// so that the DSP's signed 18-bit port takes it.
module m2_hsum (
    input  wire        clk,
    input  wire [13:0] v0, v1, v2,
    input  wire [8:0]  w0, w1, w2,
    input  wire [14:0] rec,
    output reg  [11:0] lin
);
    reg [22:0] p0a, p1a, p2a;
    reg [22:0] p0, p1, p2, p2q, s01, sum;
    reg [13:0] v0r, v1r, v2r;
    reg [8:0]  w0r, w1r, w2r;
    (* use_dsp48 = "no", mult_style = "lut" *) wire [22:0] m0 = v0r * w0r, m1 = v1r * w1r, m2 = v2r * w2r;
    reg [16:0] a;
    reg [14:0] b;
    (* use_dsp48 = "yes" *) reg [31:0] m;
    reg [31:0] mq;                      // the DSP's P register
    wire [15:0] r = {1'b0, mq[31:17]} + {15'd0, mq[16]};
    always @(posedge clk) begin
        v0r <= v0; v1r <= v1; v2r <= v2; w0r <= w0; w1r <= w1; w2r <= w2;
        p0a <= m0; p1a <= m1; p2a <= m2;
        p0  <= p0a; p1 <= p1a; p2 <= p2a;       // room for the LUT multiplier's pipeline
        s01 <= p0 + p1; p2q <= p2;
        sum <= s01 + p2q;
        a   <= sum[22:6]; b <= rec;
        m   <= a * b;
        mq  <= m;
        lin <= (r > 16'd4095) ? 12'd4095 : r[11:0];
    end
endmodule
