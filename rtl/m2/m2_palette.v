// Palette, four samples per clock: 16-bit smooth counts (12.4, 0xFFFF = inside = black) to three 12-bit linear colours each.
// Phase = count * 1365 / 1024 in 1024ths of a 48.01-count period. Table: scripts/m2_pal.py (pal.hex in the build directory).
// Latency 5 clocks. Two lanes share one dual-port table.
module m2_palette (
    input  wire         clk,
    input  wire         in_valid,
    input  wire [63:0]  in_cnt,         // lane 0 in the low 16 bits
    output wire         out_valid,
    output wire [143:0] out_smp         // lane 0 in the low 36 bits
);
    reg [4:0] v;
    initial v = 0;
    always @(posedge clk) v <= {v[3:0], in_valid};
    assign out_valid = v[4];
    genvar g, t;
    wire [39:0] ph;                     // table addresses, valid after clock 3
    wire [3:0]  in3;                    // inside, same time
    generate for (g = 0; g < 4; g = g + 1) begin : lane
        wire [15:0] c = in_cnt[16*g +: 16];
        reg [18:0] c5, c5dly;           // count * 5
        reg [26:0] c85;                 // count * 85
        reg [27:0] c1365;               // count * 5 * 273 (only bits 19..10 are used)
        reg [2:0]  ins;
        always @(posedge clk) begin
            c5    <= {3'd0, c} + {1'b0, c, 2'd0};
            c85   <= {8'd0, c5} + {4'd0, c5, 4'd0};
            c1365 <= {1'b0, c85} + {1'b0, c5dly, 8'd0};
            c5dly <= c5;
            ins   <= {ins[1:0], c == 16'hffff};
        end
        assign ph[10*g +: 10] = c1365[19:10];
        assign in3[g] = ins[2];
    end
    for (t = 0; t < 2; t = t + 1) begin : tab
        (* rom_style = "block" *) reg [35:0] rom [0:1023];
        initial $readmemh("pal.hex", rom);
        reg [35:0] ra, rb, qa, qb;
        reg ia, ib;
        always @(posedge clk) begin
            ra <= rom[ph[20*t +: 10]];      ia <= in3[2*t];
            rb <= rom[ph[20*t + 10 +: 10]]; ib <= in3[2*t + 1];
            qa <= ia ? 36'd0 : ra;
            qb <= ib ? 36'd0 : rb;
        end
        assign out_smp[72*t +: 36] = qa;
        assign out_smp[72*t + 36 +: 36] = qb;
    end endgenerate
endmodule
