// Keyframe sequencer: which keyframe is shown at what scale, and what m2_render draws next. One clock domain (the pixel clock).
// Keyframe level l has pitch d(l) = DBASE[l & 1] >> (l >> 1), half an octave finer per level. The widest keyframe (level 0) is the
// same for every target, centred on the whole set; keyframe l's centre is T(l) = T(0) r^l samples short of the target, so the target
// drifts to the screen's centre as the dive goes deeper. Within a level the view's centre is T(l) h(p) samples from the keyframe's,
// h from a table: 1 - 2^(-p / 2^22) r^(p / 2^21), and at level 0 a curve that is zero for the first quarter of the level
// and joins it at the end. So a new target, taken there, changes nothing on the screen.
// Phase p (0 .. 512 * 4096) runs within a level: scale s = 1.53 * 2^(-p / 2^22) keyframe samples per display pixel, so p = 2^21
// at one level is p = 0 at the next. Zooming in raises p, zooming out lowers it; past an end the other buffer is shown, if it
// is done, else p holds there (the picture stands still). The cruise rate is set at each switch so that a half octave lasts
// about 2.25 times the last render time (in frames), at least FMIN frames, changing by at most 1/4 per switch; the speed v
// follows it by 1/16 of the difference per frame. In the deepest level v falls at a constant rate to zero (within the level),
// the motion reverses and v rises as it fell. In the widest level v falls to zero, the next of 128 targets is taken from a table
// in a fixed shuffled order, and v rises from zero at the same scale. The braking is 17/16 of v^2 / (2 PEND), so it ends before the level does;
// the cruise rate is not changed on entering a braking level.
// newf: one clock per frame in the blanking. After it, rec_valid comes with a new frame record and, when the shown keyframe
// changes, flush with the new base comes a few clocks before.
module m2_seq #(
    parameter NX = 2964, NY = 1668, LMAX = 32, FMIN = 88, F0 = 128,
    parameter signed [44:0] DB0 = 45'h0, DB1 = 45'h0               // 10 more fraction bits; scripts/m2_tables.py prints them
) (
    input  wire         clk, rst,
    input  wire         go,                 // level: the memory is ready
    input  wire         newf,
    output reg          rec_valid,          // pulse: rec is valid in this clock
    output wire [143:0] rec,
    output reg          flush,
    output reg  [25:0]  base,               // shown keyframe
    output reg          ready,              // a keyframe is shown
    output reg          hold,               // the next keyframe was late, ever
    output reg          r_start,
    input  wire         r_done,
    output reg  [25:0]  r_base,
    output reg signed [44:0] r_x0, r_y0, r_d,   // 4.31 and 10 more fraction bits
    output reg  [15:0]  r_maxit
);
    localparam [25:0] B0 = 26'd0, B1 = 26'h0800000;
    localparam [21:0] PEND = 22'd1 << 21;           // phase length of a level

    reg  [6:0]   lfsr;                      // period 128: every target once before one repeats
    reg  [6:0]   ti, nti;                   // target of the shown keyframe, and of the other buffer
    (* ram_style = "block" *) reg [69:0] targ [0:127];          // scripts/m2_targets.txt
    initial $readmemh("tgt.hex", targ);
    reg  [69:0]  tgt, tgtm;
    always @(posedge clk) begin tgtm <= targ[nti]; tgt <= tgtm; end

    reg  [5:0]   lvl, nlvl;                 // shown level, the level in the other buffer
    reg          dir;                       // 0: in
    reg          ntgt;                      // the other buffer holds the next target's widest view
    wire signed [44:0] ntx = {{10{tgt[69]}}, tgt[69:35]}, nty = {{10{tgt[34]}}, tgt[34:0]};
    reg  [21:0]  p;
    reg  [21:0]  rate;                      // cruise phase per frame
    reg  [29:0]  v;                         // phase per frame, 8 fraction bits
    reg  [18:0]  ab;                        // braking per frame, 8 fraction bits
    reg  [9:0]   fph;                       // frames per half octave
    reg  [8:0]   rt;                        // frames the render took
    reg          rbusy, nrdy, first;

    // ---------------- next keyframe: a small machine computing the render parameters ----------------
    reg  [4:0]   cs;                        // 0 idle
    reg signed [44:0] cd;                   // 10 fraction bits more than the coordinates
    reg  signed [20:0] fx, fy;              // where the target lies in the keyframe, in samples, 8 fraction bits: T + half the keyframe
    reg  signed [53:0] mx, my;              // that times d
    reg  [32:0]  md;
    reg  [5:0]   mc;
    wire signed [44:0] dbase = nlvl[0] ? DB1 : DB0;

    // ---------------- divider: rate = 2^21 / fph, then the braking (rate << 7) / fph * 17/16 ----------------
    reg  [4:0]   dc;
    reg          d2;
    reg  [21:0]  dq;
    reg  [10:0]  dr;
    reg  [29:0]  dn;
    wire [10:0]  drn = {dr[9:0], dn[29]};
    wire         dge = drn >= {1'b0, fph};
    wire [21:0]  dqn = {dq[20:0], dge};

    // ---------------- record table ----------------
    (* ram_style = "block" *) reg [143:0] phase [0:4095];
    initial $readmemh("phase.hex", phase);
    reg  [143:0] rq;
    wire [11:0]  ridx = p[20:9];
    always @(posedge clk) rq <= phase[ridx];
    // the drift: h(p) with 19 fraction bits (level 0 in the lower half), T of {target, level} as {x, y}, each signed with 8 fraction bits
    (* ram_style = "block" *) reg [17:0] hpan [0:8191];
    initial $readmemh("hpan.hex", hpan);
    (* ram_style = "block" *) reg [37:0] tpan [0:8191];
    initial $readmemh("tpan.hex", tpan);
    reg  [17:0]  hq, hsr;
    reg  [37:0]  tq, tn, tqm, tnm;           // T two registers deep: the RAM's own and one more (timing)
    always @(posedge clk) begin hq <= hpan[{lvl != 6'd0, ridx}]; tqm <= tpan[{ti, lvl}]; tnm <= tpan[{nti, nlvl}]; tq <= tqm; tn <= tnm; end
    wire signed [18:0] tqx = tq[37:19], tqy = tq[18:0], tnx = tn[37:19], tny = tn[18:0];
    reg  signed [36:0] ox, oy;              // T * h, 27 fraction bits
    reg  [38:0]  ex, ey;
    reg  [4:0]   oc;
    assign rec = {ex, ey, rq[65:0]};

    reg  [2:0]   fs;                        // per-frame sequence
    reg          sw;                        // this frame switches keyframes
    wire [21:0]  st   = v[29:8];
    reg  [21:0]  pin, pout;                 // registered: p and v are steady long before a frame uses these
    reg          plt, vz;
    wire         in_end  = !dir && (pin >= PEND);
    wire         deep    = (lvl == LMAX), wide = (lvl == 6'd0);
    wire         brake   = dir ? wide : deep;
    wire         stopped = wide && dir && vz;
    wire         out_end = dir && (plt || stopped);
    reg  [9:0]   want, dn4;                 // registered: fph and rt are steady long before a switch uses these
    reg  [10:0]  up;
    wire [9:0]   w0 = {rt, 1'b0} + (rt >> 2) + 10'd2;
    wire [30:0]  vc = {1'b0, rate, 8'd0};
    reg  signed [30:0] ve;                  // the speed's next values, two registers deep; v moves once per frame, at fs 5
    reg  [29:0]  vp, vm, vpc, vcr;
    reg          vgt;
    wire         endlvl = dir ? (nlvl == 6'd0) : (nlvl == LMAX);   // the next keyframe's level brakes

    always @(posedge clk) begin
        rec_valid <= 0; flush <= 0; r_start <= 0;
        if (rst) begin
            lvl <= 0; nlvl <= 0; dir <= 0; ntgt <= 0; p <= 0; rate <= 0; v <= 0; ab <= 0; d2 <= 0; fph <= F0; rt <= 0; rbusy <= 0; nrdy <= 0; first <= 1;
            cs <= 0; fs <= 0; sw <= 0; ready <= 0; hold <= 0; lfsr <= 7'd1; base <= B1; dc <= 0;
            ti <= 0; nti <= 0;
        end else begin
            // ---- render parameters ----
            case (cs)
            5'd0: if (go && !rbusy && !nrdy) begin                // the other buffer is free: next keyframe's parameters
                      cd <= dbase >>> nlvl[5:1];
                      cs <= 5'd6;
                  end
            5'd6: cs <= 5'd1;                                     // tn follows nlvl by two clocks
            5'd1: begin                                           // the centre of sample 0 is half a pitch in
                      fx <= tnx + ((NX / 2) * 256 - 128); fy <= tny + ((NY / 2) * 256 - 128);
                      md <= cd[32:0]; mx <= 0; my <= 0; mc <= 6'd33; cs <= 5'd2;
                  end
            5'd2: begin                                           // one bit of d per clock
                      mx <= (mx <<< 1) + (md[32] ? fx : 21'sd0);
                      my <= (my <<< 1) + (md[32] ? fy : 21'sd0);
                      md <= md << 1; mc <= mc - 6'd1;
                      if (mc == 6'd1) cs <= 5'd3;
                  end
            5'd3: begin
                      r_start <= 1; rbusy <= 1; r_x0 <= (ntx <<< 10) - (mx >>> 8); r_y0 <= (nty <<< 10) - (my >>> 8); r_d <= cd;
                      r_maxit <= 16'd96 + {6'd0, nlvl, 4'd0} + {7'd0, nlvl, 3'd0};
                      r_base <= (base == B0) ? B1 : B0; rt <= 0; cs <= 5'd4;
                  end
            5'd4: cs <= 5'd5;                                     // done falls with the start
            5'd5: if (r_done) begin rbusy <= 0; nrdy <= 1; cs <= 5'd0; end
            default: cs <= 5'd0;
            endcase
            if (rbusy && newf && rt != 9'd400) rt <= rt + 9'd1;

            want <= (w0 > FMIN) ? w0 : FMIN;
            up   <= {1'b0, fph} + (fph >> 2);
            dn4  <= fph - (fph >> 2);
            pin  <= p + st;
            pout <= p - st;
            plt  <= (p < st);
            vz   <= (v == 30'd0);
            vp   <= v + ab;
            vm   <= v - ab;
            vgt  <= (v > ab);
            ve   <= vc - {1'b0, v};
            vpc  <= ({1'b0, vp} > vc) ? vc[29:0] : vp;
            vcr  <= v + {{3{ve[30]}}, ve[30:4]};

            // ---- division ----
            if (dc != 0) begin
                dc <= dc - 5'd1;
                dr <= dge ? drn - {1'b0, fph} : drn;
                dn <= dn << 1;
                dq <= dqn;
                if (dc == 5'd1) begin
                    if (!d2) begin rate <= dqn; d2 <= 1; dc <= 5'd30; dr <= 0; dq <= 0; dn <= {1'b0, dqn, 7'd0}; end
                    else begin ab <= dqn[18:0] + (dqn[18:0] >> 4); d2 <= 0; end
                end
            end

            // ---- one step per frame ----
            case (fs)
            3'd0: if (newf) begin
                      sw <= 0;
                      if (first) begin
                          if (nrdy) begin sw <= 1; fs <= 3'd1; end
                      end else begin
                          fs <= 3'd1;
                          if (in_end) begin
                              if (deep) begin dir <= 1; v <= 0; end
                              else if (nrdy) sw <= 1; else hold <= 1;
                          end else if (out_end) begin
                              if (nrdy) sw <= 1; else hold <= 1;
                          end else p <= dir ? pout : pin;
                      end
                  end
            3'd1: begin
                      fs <= 3'd2;
                      if (sw) begin
                          base <= (base == B0) ? B1 : B0; flush <= 1; nrdy <= 0; ready <= 1; first <= 0;
                          lvl <= nlvl; ti <= nti;
                          if (first) p <= 0;
                          else if (ntgt) begin dir <= 0; v <= 0; end
                          else p <= dir ? pout + PEND : pin - PEND;
                          // the level after this one
                          ntgt <= 0;
                          if (ntgt || first) nlvl <= 6'd1;
                          else if (!dir) begin
                              if (nlvl == LMAX) nlvl <= LMAX - 1; else nlvl <= nlvl + 6'd1;
                          end else if (nlvl == 6'd0) begin
                              nlvl <= 6'd0; ntgt <= 1; nti <= lfsr;
                              lfsr <= {lfsr[5:0], lfsr[6] ^ lfsr[5] ^ (lfsr[5:0] == 6'd0)};
                          end else nlvl <= nlvl - 6'd1;
                          if (first || ntgt || !endlvl) fph <= (want > up) ? up : (want < dn4) ? dn4 : want;
                      end
                  end
            3'd2: begin
                      fs <= 3'd3;
                      if (sw) begin dc <= 5'd30; d2 <= 0; dn <= 30'd1 << 21; dr <= 0; dq <= 0; end
                  end
            3'd3: fs <= 3'd4;                                     // the table is read
            3'd4: begin fs <= 3'd6; hsr <= hq; ox <= 0; oy <= 0; oc <= 5'd18; end
            3'd6: begin                                           // T * h, one bit of h per clock
                      ox <= (ox <<< 1) + (hsr[17] ? tqx : 19'sd0);
                      oy <= (oy <<< 1) + (hsr[17] ? tqy : 19'sd0);
                      hsr <= hsr << 1; oc <= oc - 5'd1;
                      if (oc == 5'd1) fs <= 3'd7;
                  end
            3'd7: begin
                      ex <= rq[143:105] + {{5{ox[36]}}, ox[36:3]};
                      ey <= rq[104:66] + {{5{oy[36]}}, oy[36:3]};
                      fs <= 3'd5;
                  end
            3'd5: begin
                      rec_valid <= ready; fs <= 3'd0;
                      if (brake) begin
                          if (vgt) v <= vm;
                          else begin v <= 0; if (deep) dir <= 1; end
                      end else if (deep || wide) v <= vpc;
                      else v <= vcr;
                  end
            default: fs <= 3'd0;
            endcase
        end
    end
endmodule
