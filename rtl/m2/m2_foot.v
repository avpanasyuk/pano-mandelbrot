// Footprints of successive output pixels (or lines) on the keyframe's sample grid, one per clock while adv is high.
// Pixel k covers [e0 + k*s, + width) in samples, clamped to [0, n]; i0 is its first sample and w0..w2 the weights of
// samples i0..i0+2 (overlap lengths, 8 fraction bits). Needs width >= 1 sample; above 2 it is held at 2 (the design uses up to 1.54).
// A footprint wholly past the right edge has i0 = n and zero weights: the reader must not fetch samples >= n.
// The weights of a footprint sum to its clamped width. Golden model: scripts/m2_fixed.py weights().
module m2_foot (
    input  wire               clk,
    input  wire               load,     // take e0; pixel 0 is in the accumulator on the next clock
    input  wire               adv,      // step to the next pixel
    input  wire signed [38:0] e0,       // first edge, 24 fraction bits
    input  wire [25:0]        s,        // pitch, 2.24
    input  wire [9:0]         width,    // footprint width, 2.8 (256..512), steady from one clock before load
    input  wire [12:0]        n,        // samples in this direction
    output reg  [12:0]        i0,       // 3 clocks after the accumulator value it belongs to
    output reg  [8:0]         w0, w1, w2
);
    reg signed [38:0] acc;
    always @(posedge clk)
        if (load)     acc <= e0;
        else if (adv) acc <= acc + $signed({13'd0, s});

    wire [20:0] lim = {n, 8'd0};
    reg  [20:0] lo1;
    wire signed [22:0] edge8 = acc[38:16];
    always @(posedge clk)
        lo1 <= edge8[22] ? 21'd0 : (edge8[21:0] > {1'b0, lim}) ? lim : edge8[20:0];

    reg  [9:0]  wid;
    always @(posedge clk) wid <= (width > 10'd512) ? 10'd512 : width;

    wire [20:0] room = lim - lo1;
    reg  [12:0] i2;
    reg  [8:0]  first2;                 // length left in the first sample, 1..256
    reg  [9:0]  span2;
    always @(posedge clk) begin
        i2     <= lo1[20:8];
        first2 <= 9'd256 - {1'b0, lo1[7:0]};
        span2  <= (room < {11'd0, wid}) ? room[9:0] : wid;
    end

    wire [8:0] a    = (span2 < {1'b0, first2}) ? span2[8:0] : first2;
    wire [9:0] rest = span2 - {1'b0, a};
    wire [8:0] b    = (rest < 10'd256) ? rest[8:0] : 9'd256;
    always @(posedge clk) begin
        i0 <= i2; w0 <= a; w1 <= b; w2 <= rest - {1'b0, b};
    end
endmodule
