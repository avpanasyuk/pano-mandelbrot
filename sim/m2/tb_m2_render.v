`timescale 1ns/1ps
// m2_render (2 cores, 32 x 10 keyframe) into a masked memory model with bounded FIFOs and slow phases: all samples once, right
// place and value (keyr.txt, gen_keyfill.py), done only after the last, a second start at a new base works too.
module tb_m2_render;
    localparam NX = 32, NY = 10;
    reg clk = 0; always #3.333 clk = ~clk;
    reg rst = 1, start = 0; reg [25:0] base = 0; wire done; wire [1:0] we, ce; wire [127:0] wd; wire [15:0] wm; wire [59:0] ca;
    reg [71:0] df [0:127]; reg [29:0] cf [0:7]; integer dc [0:1], cc [0:1], dr [0:1], dw [0:1], cr [0:1], cw [0:1], tc [0:1], lost = 0, sc = 0;
    wire [1:0] dfull = {dc[1] >= 64, dc[0] >= 64}, cfull = {cc[1] >= 4, cc[0] >= 4};
    m2_render #(.NX(NX), .NY(NY), .NCORE(2)) dut (.clk(clk), .rst(rst), .start(start), .done(done), .base(base), .x0(-45'sd222314040971),
        .y0(45'sd2102896030920), .d(45'sd4045), .maxit(16'd51), .wr_en(we), .wr_data(wd), .wr_mask(wm), .wr_full(dfull),
        .cmd_en(ce), .cmd_addr(ca), .cmd_full(cfull));
    reg [15:0] want [0:NX*NY-1]; reg [15:0] mem [0:NX*NY-1]; integer cnt [0:NX*NY-1];
    integer i, j, g, row, col, a, errs = 0, t, pass, early; reg [63:0] pd; reg [7:0] pm;
    always @(posedge clk) begin
        sc = sc + 1;
        for (g = 0; g < 2; g = g + 1) begin
            if (tc[g] > 0) tc[g] = tc[g] - 1;
            else if (cc[g] > 0) begin
                pd = df[64*g + dr[g]][63:0]; pm = df[64*g + dr[g]][71:64]; dr[g] = (dr[g] + 1) & 63; dc[g] = dc[g] - 1;
                a = cf[4*g + cr[g]] - base; row = (a / 6144) * 2 + g; col = (a % 6144) / 2;
                if (a < 0 || col >= NX || row >= NY) begin errs = errs + 1; $display("MISMATCH address %h", cf[4*g + cr[g]]); end
                else for (j = 0; j < 4; j = j + 1) if (pm[2*j +: 2] == 0) begin
                    mem[row*NX + col + j] = pd[16*j +: 16]; cnt[row*NX + col + j] = cnt[row*NX + col + j] + 1;
                end else if (pm[2*j +: 2] != 3) begin errs = errs + 1; $display("MISMATCH mask"); end
                cr[g] = (cr[g] + 1) & 3; cc[g] = cc[g] - 1; tc[g] = (sc & 2048) ? 40 : 3;
            end
            if (we[g]) begin if (dc[g] >= 64) lost = lost + 1; else begin df[64*g + dw[g]] = {wm[8*g +: 8], wd[64*g +: 64]}; dw[g] = (dw[g] + 1) & 63; dc[g] = dc[g] + 1; end end
            if (ce[g]) begin if (cc[g] >= 4) lost = lost + 1; else begin cf[4*g + cw[g]] = ca[30*g +: 30]; cw[g] = (cw[g] + 1) & 3; cc[g] = cc[g] + 1; end end
        end
    end
    initial begin
        $readmemh("keyr.txt", want);
        for (g = 0; g < 2; g = g + 1) begin dc[g] = 0; cc[g] = 0; dr[g] = 0; dw[g] = 0; cr[g] = 0; cw[g] = 0; tc[g] = 0; end
        repeat (5) @(negedge clk); rst = 0; repeat (60) @(negedge clk);
        for (pass = 0; pass < 2; pass = pass + 1) begin
            for (i = 0; i < NX * NY; i = i + 1) begin cnt[i] = 0; mem[i] = 0; end
            base = pass * 8388608; start = 1; @(negedge clk); start = 0;
            t = 0; early = 0;
            while (!done && t < 200000) begin
                @(negedge clk); t = t + 1;
            end
            for (i = 0; i < NX * NY; i = i + 1)
                if (cnt[i] != 1 || mem[i] !== want[i]) begin errs = errs + 1; if (errs < 8) $display("MISMATCH pass %0d sample %0d: %h x%0d want %h", pass, i, mem[i], cnt[i], want[i]); end
            $display("pass %0d clocks %0d lost %0d", pass, t, lost);
        end
        if (lost != 0 || !done) errs = errs + 1;
        if (errs == 0) $display("PASS render"); else $display("FAIL render errs %0d done %b", errs, done);
        $finish;
    end
endmodule
