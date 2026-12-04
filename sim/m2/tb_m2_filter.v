`timescale 1ns/1ps
// m2_foot + m2_hsum against scripts/m2_fixed.py (sim/m2/gen_vectors.py writes vec.txt).
module tb_m2_filter;
    reg clk = 0; always #3.367 clk = ~clk;
    reg load = 0, adv = 0; reg [38:0] e0; reg [25:0] s; reg [9:0] width; reg [12:0] n; reg [14:0] rec;
    wire [12:0] i0; wire [8:0] w0, w1, w2; wire [11:0] lin;
    reg [13:0] v0 = 0, v1 = 0, v2 = 0;
    m2_foot u_f (.clk(clk), .load(load), .adv(adv), .e0(e0), .s(s), .width(width), .n(n), .i0(i0), .w0(w0), .w1(w1), .w2(w2));
    m2_hsum u_h (.clk(clk), .v0(v0), .v1(v1), .v2(v2), .w0(w0), .w1(w1), .w2(w2), .rec(rec), .lin(lin));
    reg [12:0] gi [0:1919];
    reg [8:0]  g0 [0:1919], g1 [0:1919], g2 [0:1919];
    reg [13:0] a0 [0:1919], a1 [0:1919], a2 [0:1919];
    reg [11:0] gl [0:1919];
    reg [15:0] t0, t1, t2, t3, t4, t5, t6, t7;
    integer f, r, k, c, q, errs, errl, seen, seenl, cases, want, stalled, bad, dpx, dval;
    reg go;
    reg [10:0] pos, foot_px [0:8];
    reg [8:0] foot_ok;
    reg [9:0] lpv;
    reg [10:0] lp [0:9];
    initial begin
        lpv = 0; errs = 0; errl = 0; want = -1; stalled = 0; bad = 0; seen = 0; seenl = 0; cases = 0; dpx = 0; dval = 0;
        f = $fopen("vec.txt", "r");
        r = $fscanf(f, "%d", want);
        while (cases < want) begin
            r = $fscanf(f, "%h %h %h %h %h", e0, s, width, n, rec);
            if (r != 5) bad = bad + 1;
            for (k = 0; k < 1920; k = k + 1) begin
                r = $fscanf(f, "%h %h %h %h %h %h %h %h", t0, t1, t2, t3, t4, t5, t6, t7);
                gi[k] = t0; g0[k] = t1; g1[k] = t2; g2[k] = t3; a0[k] = t4; a1[k] = t5; a2[k] = t6; gl[k] = t7;
            end
            cases = cases + 1;
            // odd cases hold adv high through load (load must win); even cases stall adv at random. pos is the pixel in
            // the accumulator; foot_px[d] is the pixel d clocks ago.
            @(negedge clk) begin load = 1; adv = cases[0]; end
            @(negedge clk) begin load = 0; pos = 0; foot_ok = 0; end
            for (q = 0; q < 9; q = q + 1) foot_px[q] = 0;
            for (c = 0; c < 6000 && !(lpv[9] && lp[9] == 1919); c = c + 1) begin
                go = cases[0] || ($random & 1);
                adv = go && pos != 1919;
                if (!go) stalled = stalled + 1;
                // before this clock: foot_px[d], valid foot_ok[d]
                if (foot_ok[2]) begin
                    seen = seen + 1;
                    if (!foot_ok[3] || foot_px[2] != foot_px[3]) dpx = dpx + 1;     // a pixel not seen on the previous clock
                    if (i0 !== gi[foot_px[2]] || w0 !== g0[foot_px[2]] || w1 !== g1[foot_px[2]] || w2 !== g2[foot_px[2]]) begin
                        errs = errs + 1;
                        if (errs < 10) $display("FOOT MISMATCH case %0d px %0d: %0d %0d %0d %0d want %0d %0d %0d %0d",
                            cases, foot_px[2], i0, w0, w1, w2, gi[foot_px[2]], g0[foot_px[2]], g1[foot_px[2]], g2[foot_px[2]]);
                    end
                    if (w0 + w1 + w2 > 512 || i0 > n || (i0 == n && (w0 | w1 | w2) != 0)) bad = bad + 1;
                    v0 = a0[foot_px[2]]; v1 = a1[foot_px[2]]; v2 = a2[foot_px[2]];
                end
                if (lpv[8]) begin
                    seenl = seenl + 1;
                    if (!lpv[9] || lp[8] != lp[9]) dval = dval + 1;
                    if (lin !== gl[lp[8]]) begin
                        errl = errl + 1;
                        if (errl < 10) $display("LIN MISMATCH case %0d px %0d: %0d want %0d", cases, lp[8], lin, gl[lp[8]]);
                    end
                end
                // step the trackers as the next rising edge will
                for (q = 9; q > 0; q = q - 1) lp[q] = lp[q-1];
                lpv = {lpv[8:0], foot_ok[2]}; lp[0] = foot_px[2];
                for (q = 8; q > 0; q = q - 1) foot_px[q] = foot_px[q-1];
                foot_px[0] = pos; foot_ok = {foot_ok[7:0], 1'b1};
                if (adv) pos = pos + 1;
                @(negedge clk);
            end
            lpv = 0;
            adv = 0;
        end
        if (errs == 0 && errl == 0 && bad == 0 && cases == want && want > 0 && stalled > 1000 && dpx == want*1920 && dval == want*1920)
            $display("PASS %0d pixels (footprints), %0d pixels (values), %0d + %0d clocks, %0d cases, %0d stalls", dpx, dval, seen, seenl, cases, stalled);
        else
            $display("FAIL foot %0d lin %0d bad %0d cases %0d of %0d pixels %0d %0d", errs, errl, bad, cases, want, dpx, dval);
        // an overwide footprint is held at two samples
        e0 = 0; s = 26'h1000000; width = 10'd900; n = 13'd2000; adv = 0;
        repeat (2) @(negedge clk);
        load = 1; @(negedge clk); load = 0;
        repeat (4) @(negedge clk);
        if (w0 + w1 + w2 == 512) $display("PASS width clamp"); else $display("FAIL width clamp %0d %0d %0d", w0, w1, w2);
        $finish;
    end
endmodule
