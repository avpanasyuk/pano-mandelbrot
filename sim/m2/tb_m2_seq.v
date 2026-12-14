`timescale 1ns/1ps
// m2_seq with a fake renderer of random duration (some late): over several dives, the shown pitch x scale changes smoothly from
// frame to frame, also at a new target (so does the view's centre, in display pixels), the view stays inside the keyframe, a shown buffer is always a completed render of the level it claims, the renderer
// never gets the shown buffer, in the first 12000 frames (nothing late) the speed changes by under 4 % of full per frame, and both ends are reached.
module tb_m2_seq #(parameter LMAX = 6, PIX = 1920, LINES = 1080);
    reg clk = 0; always #3.367 clk = ~clk;
    reg rst = 1, go = 0, newf = 0; wire rv, flush, ready, hold, rs; wire [143:0] rec; wire [25:0] base, rb; reg rd = 0;
    wire signed [44:0] rx0, ry0, rdp; wire [15:0] mx;
    m2_seq #(.LMAX(LMAX), .DB0(45'h0be85a214), .DB1(45'h086b82aae)) dut (.clk(clk), .rst(rst), .go(go), .newf(newf), .rec_valid(rv), .rec(rec), .flush(flush),
        .base(base), .ready(ready), .hold(hold), .r_start(rs), .r_done(rd), .r_base(rb), .r_x0(rx0), .r_y0(ry0), .r_d(rdp), .r_maxit(mx));
    integer dur = 0, frames = 0, errs = 0, switches = 0, jumps = 0, holds = 0, maxl = 0, dive = 0, seed = 5, k, stalled = 0;
    // what each buffer holds: pitch, centre; valid when done
    reg signed [44:0] bd [0:1], bx [0:1], by [0:1]; reg [1:0] bv = 0; reg pend = 0; reg pb;
    real z, zl, r, s, lr = 0, lrl = 0, dmax = 0; integer tj; reg havel = 0; reg newt = 0; wire sh = (base != 0);
    real ccx, ccy, cxl, cyl, pdx, pdy, pxl, pyl, ex, ey, pmax, amax, tmax; reg [6:0] til; integer pstop;
    // every keyframe against the formula (its centre is target - T(0) r^l pitches), and no target drawn twice in the few draws seen here
    reg [69:0] tg [0:127]; reg [127:0] seen; real gx, gy, gd, gr, gp; reg signed [34:0] sx, sy; integer ndraw, rep, li; reg [6:0] lt;
    initial begin $readmemh("tgt.hex", tg); seen = 0; ndraw = 0; rep = 0; lt = 0; end
    always @(posedge clk) if (rs) begin
        sx = tg[dut.nti][69:35]; sy = tg[dut.nti][34:0]; gr = 1.0; gd = 3196428820.0; gp = gd / 2199023255552.0;
        for (li = 0; li < dut.nlvl; li = li + 1) begin gr = gr * 0.67 * 1.41421356237; gd = gd / 1.41421356237; end
        gx = sx * 1024.0 - (1481.5 + (sx / 2147483648.0 + 0.6) / gp * gr) * gd;
        gy = sy * 1024.0 - (833.5 + sy / 2147483648.0 / gp * gr) * gd;
        if (gx - rx0 > 0.004 * gd + 2000 || rx0 - gx > 0.004 * gd + 2000 || gy - ry0 > 0.004 * gd + 2000 || ry0 - gy > 0.004 * gd + 2000 || gd - rdp > 2 || rdp - gd > 2) begin
            errs = errs + 1; if (errs < 8) $display("MISMATCH placement level %0d target %0d: %f %f", dut.nlvl, dut.nti, rx0 - gx, ry0 - gy);
        end
        if (dut.nti != lt) begin lt = dut.nti; ndraw = ndraw + 1; if (ndraw < 128 && seen[lt]) rep = rep + 1; seen[lt] = 1; end
    end
    initial begin pstop = 0; pmax = 0; amax = 0; tmax = 0; pxl = 0; pyl = 0; til = 0; end
    always @(posedge clk) begin
        if (rs) begin
            if (rb == base && ready) begin errs = errs + 1; $display("MISMATCH render into the shown buffer"); end
            pb = (rb != 0); bd[pb] = rdp; bx[pb] = rx0; by[pb] = ry0; bv[pb] = 0; pend = 1; rd <= 0;
            dur = 5 + ($random(seed) & 31); if (frames > 8000 && ($random(seed) & 1)) dur = dur + 25; if (frames > 12000 && ($random(seed) & 7) == 0) dur = 150;
            if (frames > 24000) dur = 500;
            if (mx < 96 || mx > 4094) begin errs = errs + 1; $display("MISMATCH maxit %0d", mx); end
        end
        if (newf && pend) begin dur = dur - 1; if (dur <= 0) begin pend = 0; bv[pb] = 1; rd <= 1; end end
        if (dut.fs == 1 && dut.sw && dut.ntgt) begin if (dut.p > pstop) pstop = dut.p; if (dut.p >= 524288) begin errs = errs + 1; $display("MISMATCH stop outside the flat quarter, p %0d", dut.p); end end
        if (flush) begin switches = switches + 1; if (!bv[sh]) begin errs = errs + 1; $display("MISMATCH shown buffer not rendered"); end end
    end
    initial begin
        repeat (5) @(negedge clk); rst = 0; repeat (5) @(negedge clk); go = 1;
        for (frames = 0; frames < 64000; frames = frames + 1) begin
            newf = 1; @(negedge clk); newf = 0; repeat (160) @(negedge clk);
            if (ready) begin
                s = rec[65:40] / 16777216.0; zl = z; z = bd[sh] * s;
                ex = rec[143:105] / 16777216.0; ey = rec[104:66] / 16777216.0;
                if (ex < 1.0 || ey < 1.0 || ex + PIX * s > 2963.0 || ey + LINES * s > 1667.0) begin errs = errs + 1; if (errs < 8) $display("MISMATCH view outside %f %f", ex, ey); end
                ccx = 1.0 * bx[sh] + (ex + PIX / 2 * s - 0.5) * bd[sh]; ccy = 1.0 * by[sh] + (ey + LINES / 2 * s - 0.5) * bd[sh];
                if (!havel) begin cxl = ccx; cyl = ccy; havel = 1; end
                else begin
                    r = z / zl; tj = 0;
                    pdx = (ccx - cxl) / z; pdy = (ccy - cyl) / z; cxl = ccx; cyl = ccy;
                    if (pdx > pmax) pmax = pdx; if (-pdx > pmax) pmax = -pdx; if (pdy > pmax) pmax = pdy; if (-pdy > pmax) pmax = -pdy;
                    if (frames < 12000) begin
                        if (pdx - pxl > amax) amax = pdx - pxl; if (pxl - pdx > amax) amax = pxl - pdx;
                        if (pdy - pyl > amax) amax = pdy - pyl; if (pyl - pdy > amax) amax = pyl - pdy;
                    end
                    pxl = pdx; pyl = pdy;
                    if (dut.ti != til) begin
                        jumps = jumps + 1; til = dut.ti; tj = 1;
                        if (pdx > tmax) tmax = pdx; if (-pdx > tmax) tmax = -pdx; if (pdy > tmax) tmax = pdy; if (-pdy > tmax) tmax = -pdy;
                    end
                    if (r > 1.025 || r < 0.975) begin errs = errs + 1; if (errs < 8) $display("MISMATCH frame %0d scale ratio %f", frames, r); end
                    lr = r - 1.0;
                    if (frames < 12000) begin
                        if (hold) begin errs = errs + 1; if (errs < 8) $display("MISMATCH late at frame %0d", frames); end
                        if (lr - lrl > dmax) dmax = lr - lrl;
                        if (lrl - lr > dmax) dmax = lrl - lr;
                        if (lr - lrl > 0.00032 || lrl - lr > 0.00032) begin errs = errs + 1; if (errs < 8) $display("MISMATCH frame %0d speed %f to %f", frames, lrl, lr); end
                    end
                    lrl = lr;
                end
            end
            if (dut.lvl > maxl) maxl = dut.lvl;
            if (hold) holds = 1;
            if (dut.fph < 88 || dut.rate > 23831) begin errs = errs + 1; if (errs < 8) $display("MISMATCH fph %0d rate %0d", dut.fph, dut.rate); end
        end
        $display("largest speed change %f, centre step %f px, its change %f px, at a new target %f px, stop at p %0d at most", dmax, pmax, amax, tmax, pstop); $display("targets drawn %0d, repeats %0d", ndraw, rep); $display("last fph %0d", dut.fph); $display("frames %0d switches %0d new targets %0d deepest level %0d late %0d", frames, switches, jumps, maxl, holds);
        if (errs == 0 && rep == 0 && pmax < 8.0 && amax < 1.0 && tmax < 0.02 && dut.fph == 902 && maxl == LMAX && jumps >= 2 && switches > 20) $display("PASS seq (deepest level %0d)", LMAX); else $display("FAIL seq errs %0d", errs);
        $finish;
    end
endmodule
