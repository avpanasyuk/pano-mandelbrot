// Vertical stage: keyframe rows in, four samples of three 12-bit linear colours per clock, vertical sums out.
// A row belongs to one output line, or to two if a line ends inside it; with edge-to-edge footprints and s >= 1 a row
// that ends one line and starts the next gives the two lines weights that add up to 256, so the second product is
// sample*256 - first and each row is read once. Golden model: scripts/m2_vert.py.
// Row controls, steady over the row's beats: w (1..256) weight in the current line; fresh: this is the current line's
// first row; last: the current line ends in this row; carry: the rest of the row starts the next line (then that
// line's next row has fresh = 0).
// Lane = column mod 4, so each lane owns one accumulator RAM. The same group address must not come back within 4 clocks.
// m2_rowseq owns the limits: s >= 1, 1 <= w <= 256, and a line total of at most 512, which keeps a sum in 21 bits.
// out_sum means something only with out_valid; power-up RAM contents never reach it because a frame starts fresh.
module m2_vstage #(parameter AW = 10) (
    input  wire          clk,
    input  wire          in_valid,
    input  wire [AW-1:0] in_addr,       // column / 4
    input  wire [143:0]  in_smp,        // lane 0 in the low 36 bits; a lane is {c2, c1, c0}
    input  wire [8:0]    w,
    input  wire          fresh, last, carry,
    output reg           out_valid,
    output reg  [AW-1:0] out_addr,
    output reg  [167:0]  out_sum        // lane 0 in the low 42 bits; a lane is three 14-bit sums (21-bit sums >> 7)
);
    // clock 1: inputs; 2: multiplier; 3: product; 4: sums; 5: RAM write and output
    reg          v1, v2, v3, v4, l1, l2, l3, l4, c1, c2, c3, c4, f1, f2, f3;
    reg [AW-1:0] a1, a2, a3, a4;
    reg [8:0]    w1;
    always @(posedge clk) begin
        v1 <= in_valid; a1 <= in_addr; w1 <= w; l1 <= last; c1 <= carry; f1 <= fresh;
        v2 <= v1; a2 <= a1; l2 <= l1; c2 <= c1; f2 <= f1;
        v3 <= v2; a3 <= a2; l3 <= l2; c3 <= c2; f3 <= f2;
        v4 <= v3; a4 <= a3; l4 <= l3; c4 <= c3;
        out_valid <= v4 & l4; out_addr <= a4;
    end
    initial begin v1 = 0; v2 = 0; v3 = 0; v4 = 0; out_valid = 0; end

    genvar g, k;
    generate for (g = 0; g < 4; g = g + 1) begin : lane
        (* ram_style = "block" *) reg [62:0] acc [0:(1<<AW)-1];
        reg  [62:0] rd, rdq;
        wire [62:0] nxt;
        always @(posedge clk) begin
            rd  <= acc[a1];             // data at clock 2
            rdq <= rd;                  // clock 3, beside the product
            if (v4) acc[a4] <= nxt;
        end
        for (k = 0; k < 3; k = k + 1) begin : col
            reg [11:0] s1, s2, s3;
            (* use_dsp48 = "yes" *) reg [20:0] m2;
            reg [20:0] m3, sum4, rest4;
            always @(posedge clk) begin
                s1 <= in_smp[36*g + 12*k +: 12]; s2 <= s1; s3 <= s2;
                m2 <= s1 * w1;
                m3 <= m2;
                sum4  <= (f3 ? 21'd0 : rdq[21*k +: 21]) + m3;
                rest4 <= {1'b0, s3, 8'd0} - m3;
                out_sum[42*g + 14*k +: 14] <= sum4[20:7];
            end
            assign nxt[21*k +: 21] = c4 ? rest4 : sum4;
        end
    end endgenerate
endmodule
