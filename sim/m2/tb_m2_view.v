`timescale 1ns/1ps
// m2_view with a model of the two read ports that computes the keyframe: latency 60-91 clocks from the command, 0.7 words per clock
// (the board's measured 833 MB/s); the first 20 lines of one frame against
// gen_view.py, with the pixels exactly under de. Full line rate, so an underrun shows as well.
module mcb_view_port #(parameter CHIP = 0) (
    input wire clk, input wire cmd_en, input wire [5:0] cmd_bl, input wire [29:0] cmd_addr, output reg cmd_full,
    input wire rd_en, output wire rd_empty, output wire [63:0] rd_data);
    reg [35:0] cq [0:15]; reg [63:0] dq [0:127];
    integer ch = 0, ct = 0, dh = 0, dt = 0, now = 0, k = 0, due [0:15]; reg busy = 0; reg [5:0] bl; reg [29:0] a;
    integer w, q, col, row, j; reg [63:0] v; reg [15:0] c;
    initial cmd_full = 0;
    assign rd_empty = (dh == dt);
    assign rd_data = dq[dt % 128];
    always @(posedge clk) begin
        now = now + 1;
        if (cmd_en) begin cq[ch % 16] = {cmd_bl, cmd_addr}; due[ch % 16] = now + 60 + ($random & 31); ch = ch + 1; end
        if (rd_en && !rd_empty) dt = dt + 1;
        if (!busy && ch != ct) begin {bl, a} = cq[ct % 16]; busy = 1; k = 0; end
        if (busy && now >= due[ct % 16] && ($random & 1023) < 716) begin
            q = a + 8 * k; row = (q / 6144) * 2 + CHIP; col = (q % 6144) / 2;
            for (j = 0; j < 4; j = j + 1) begin
                c = (row * 37 + (col + j) * 11 + ((row * (col + j)) >> 5)) & 16'h3fff;
                if ((row & 31) == 5) c = 16'hffff;
                v[16*j +: 16] = c;
            end
            dq[dh % 128] = v; dh = dh + 1; k = k + 1;
            if (k > bl) begin busy = 0; ct = ct + 1; end
        end
        cmd_full <= (ch - ct >= 4);
    end
endmodule
module tb_m2_view #(
    parameter H_ACT = 1920, H_FP = 88, H_SYNC = 44, H_TOT = 2200, HS_POS = 1,
    parameter V_ACT = 1080, V_FP = 4,  V_SYNC = 5,  V_TOT = 1125, VS_POS = 1);
    reg clk = 0; always #3.365 clk = ~clk;
    reg rst = 1, ready = 0;
    wire hs, vs, de, fault; wire [7:0] r, g, b; wire [1:0] ce, cf, re, em; wire [11:0] bl; wire [59:0] ad; wire [63:0] da, db;
    m2_view #(.H_ACT(H_ACT), .H_FP(H_FP), .H_SYNC(H_SYNC), .H_TOT(H_TOT), .HS_POS(HS_POS),
        .V_ACT(V_ACT), .V_FP(V_FP), .V_SYNC(V_SYNC), .V_TOT(V_TOT), .VS_POS(VS_POS)) dut (.clk(clk), .rst(rst), .ready(ready), .hs(hs), .vs(vs), .de(de), .r(r), .g(g), .b(b), .fault(fault),
        .cmd_en(ce), .cmd_bl(bl), .cmd_addr(ad), .cmd_full(cf), .rd_en(re), .rd_empty(em), .rd_data({db, da}));
    mcb_view_port #(0) pa (.clk(clk), .cmd_en(ce[0]), .cmd_bl(bl[5:0]), .cmd_addr(ad[29:0]), .cmd_full(cf[0]), .rd_en(re[0]), .rd_empty(em[0]), .rd_data(da));
    mcb_view_port #(1) pb (.clk(clk), .cmd_en(ce[1]), .cmd_bl(bl[11:6]), .cmd_addr(ad[59:30]), .cmd_full(cf[1]), .rd_en(re[1]), .rd_empty(em[1]), .rd_data(db));
    reg [23:0] want [0:20*H_ACT-1];
    integer n = 0, errs = 0, vsseen = 0; reg ovq = 0, go = 0;
    // the resampler's own valid, two clocks of encoder later, must be exactly de
    always @(negedge clk) begin
        if (vs) vsseen = 1;
        if (go && n < 20 * H_ACT) begin
            if (de !== ovq) begin errs = errs + 1; if (errs < 8) $display("MISMATCH de %b pixel valid %b at pixel %0d", de, ovq, n); end
            if (de) begin
                if ({b, g, r} !== want[n]) begin errs = errs + 1; if (errs < 8) $display("MISMATCH pixel %0d: %h want %h", n, {b, g, r}, want[n]); end
                n = n + 1;
            end
        end
    end
    always @(posedge clk) ovq <= dut.ov1;
    initial begin
        $readmemh("view.txt", want);
        repeat (8) @(negedge clk); rst = 0; ready = 1; @(negedge clk);
        dut.u_tim.y = V_ACT; dut.u_tim.x = H_TOT - 100;          // skip to the blanking
        repeat (200) @(negedge clk);
        go = 1;
        while (n < 20 * H_ACT && $time < 2000000) @(negedge clk);
        if (errs == 0 && n == 20 * H_ACT && !fault && vsseen) $display("PASS view %0d pixels", n); else $display("FAIL view errs %0d pixels %0d fault %b vsync %0d", errs, n, fault, vsseen);
        $finish;
    end
endmodule
